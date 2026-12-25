# frozen_string_literal: true

require 'json'
require 'lutaml/model'

module Ceradoc
  module Native
    # Materializes the native engine's wire JSON back into Ruby model
    # objects through the lutaml generated mappings (#543).
    #
    # The wire carries the explicit parse shape, while lutaml's
    # loader re-applies defaults for attributes omitted from the input.
    # After the framework loads the tree (including polymorphic dispatch
    # through the models' generated mappings), attributes absent from the
    # source wire are marked as using their default so a round-trip
    # serialization preserves the wire shape.
    module Materializer
      ROOTS = {
        'adoc' => 'Ceradoc::AsciiDoc::Model::Document',
        'md' => 'Ceradoc::Markdown::Document',
        'core' => 'Ceradoc::CoreModel::DocumentElement'
      }.freeze

      module_function

      # Parse wire JSON text and materialize the model tree for +layer+.
      def from_json(layer, text)
        key = layer.to_s
        raise ArgumentError, "unknown materializer layer #{layer.inspect}" unless ROOTS.key?(key)

        raw = JSON.parse(text)
        original = raw if %w[adoc core].include?(key)
        raw = normalize_markdown_children(raw) if key == 'md'
        raw = normalize_adoc_nodes(raw) if key == 'adoc'
        raw = strip_core_rich_fields(raw) if key == 'core'
        root = root_class(key, raw)
        model = root.from_hash(prepare_model_hash(raw, key))
        preserve_omitted_defaults(model, raw)
        restore_adoc_string_cells(model, original) if key == 'adoc'
        restore_core_definition_children(model, original) if key == 'core'
        model
      end

      # Instantiate every nested model node from its wire discriminator
      # before the root loads. Lutaml's polymorphic class-map resolution
      # reads class-level mapping state that a non-main Ractor cannot rely
      # on; explicit nested materialization keeps worker output identical
      # to the main Ractor's without publishing mutable class state.
      def prepare_model_tree(value, layer)
        case value
        when Array
          value.map { |item| prepare_model_tree(item, layer) }
        when Hash
          klass = node_class(value, layer)
          return prepare_model_hash(value, layer) unless klass

          klass.from_hash(prepare_model_hash(value, layer))
        else
          value
        end
      end

      def prepare_model_hash(hash, layer)
        hash.transform_values { |value| prepare_value(value, layer) }
      end

      def prepare_value(value, layer)
        case value
        when Array
          value.map { |item| prepare_model_tree(item, layer) }
        when Hash
          prepare_model_hash(value, layer)
        else
          value
        end
      end

      def node_class(hash, layer)
        discriminator = layer == 'core' ? 'type' : 'model'
        wire = hash[discriminator]
        return nil unless wire

        klass = model_registry(layer)[wire]
        return klass if klass.is_a?(Class)
        return Object.const_get(klass) if klass.is_a?(String)

        nil
      rescue NameError
        nil
      end

      def model_registry(layer)
        case layer
        when 'core' then Ceradoc::CoreModel::TYPE_TO_CLASS
        when 'adoc' then Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS
        when 'md' then Ceradoc::Markdown::Serialization::TYPE_TO_CLASS
        else {}
        end
      end

      # Markdown from_core wire carries bare text runs in `children` and
      # `blocks` collections; wrap them as Text model records before
      # lutaml loads.
      def normalize_markdown_children(value)
        case value
        when Array
          value.map { |item| normalize_markdown_children(item) }
        when Hash
          value.each_with_object({}) do |(k, v), out|
            out[k] = if %w[children blocks].include?(k) && v.is_a?(Array)
                       v.map do |child|
                         child.is_a?(String) ? { 'model' => 'Text', 'attributes' => [], 'content' => child } : normalize_markdown_children(child)
                       end
                     else
                       normalize_markdown_children(v)
                     end
          end
        else
          value
        end
      end

      # AsciiDoc from_core wire keeps plain table-cell runs as strings;
      # TableCell.content is a polymorphic Base collection, so wrap them
      # as TextElement records before lutaml loads.
      def normalize_adoc_nodes(value)
        case value
        when Array
          value.map { |item| normalize_adoc_nodes(item) }
        when Hash
          out = value.transform_values { |v| normalize_adoc_nodes(v) }
          if out['model'] == 'TableCell' && out['content'].is_a?(Array)
            out['content'] = out['content'].map do |item|
              item.is_a?(String) ? { 'model' => 'TextElement', 'content' => [item], 'line_break' => '' } : item
            end
          end
          out
        else
          value
        end
      end

      # `TableCell.content` is a polymorphic collection that accepts plain
      # strings in Ruby constructors; lutaml's from_hash casts them
      # strictly. Restore the original literal string runs after loading
      # so table-cell serialization matches the source model.
      def restore_adoc_string_cells(model, raw)
        return unless model.is_a?(Lutaml::Model::Serializable) && raw.is_a?(Hash)

        if raw['model'] == 'TableCell' && model.is_a?(Ceradoc::AsciiDoc::Model::TableCell)
          values = raw['content']
          if values.is_a?(Array) && values.any?(String)
            loaded = Array(model.content)
            model.content = values.each_with_index.map do |item, index|
              item.is_a?(String) ? item : loaded[index]
            end
          end
        end

        model.class.attributes.each_key do |name|
          value = model.public_send(name)
          raw_value = raw[name.to_s]
          if value.is_a?(Array)
            value.each_with_index do |item, index|
              restore_adoc_string_cells(item, raw_value.is_a?(Array) ? raw_value[index] : nil)
            end
          elsif value.is_a?(Lutaml::Model::Serializable)
            restore_adoc_string_cells(value, raw_value)
          end
        end
      end

      def strip_core_rich_fields(value)
        case value
        when Array
          value.map { |item| strip_core_rich_fields(item) }
        when Hash
          value.each_with_object({}) do |(k, v), out|
            next if %w[term_children definition_children].include?(k)

            out[k] = strip_core_rich_fields(v)
          end
        else
          value
        end
      end

      def restore_core_definition_children(model, raw)
        return unless model.is_a?(Lutaml::Model::Serializable) && raw.is_a?(Hash)

        if raw['type'] == 'DefinitionItem' && model.is_a?(Ceradoc::CoreModel::DefinitionItem)
          model.term_children = Array(raw['term_children']).map { |child| child.is_a?(String) ? child : materialize_core_node(child) }
          model.definition_children = Array(raw['definition_children']).map { |child| child.is_a?(String) ? child : materialize_core_node(child) }
        end

        model.class.attributes.each_key do |name|
          value = model.public_send(name)
          raw_value = raw[name.to_s]
          if value.is_a?(Array)
            value.each_with_index do |item, index|
              restore_core_definition_children(item, raw_value.is_a?(Array) ? raw_value[index] : nil)
            end
          elsif value.is_a?(Lutaml::Model::Serializable)
            restore_core_definition_children(value, raw_value)
          end
        end
      end

      def materialize_core_node(raw)
        klass = root_class('core', raw)
        node = klass.from_hash(strip_core_rich_fields(raw))
        preserve_omitted_defaults(node, strip_core_rich_fields(raw))
        node
      end

      def root_class(layer, raw)
        wire = case layer
               when 'core' then raw.is_a?(Hash) ? raw['type'] : nil
               when 'adoc', 'md' then raw.is_a?(Hash) ? raw['model'] : nil
               end
        registry = case layer
                   when 'core' then Ceradoc::CoreModel::TYPE_TO_CLASS
                   when 'adoc' then Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS
                   when 'md' then Ceradoc::Markdown::Serialization::TYPE_TO_CLASS
                   end
        klass = registry && wire ? registry[wire] : nil
        return Object.const_get(klass) if klass.is_a?(String)
        return klass if klass.is_a?(Class)

        Object.const_get(ROOTS.fetch(layer))
      end

      def preserve_omitted_defaults(model, raw)
        return unless model.is_a?(Lutaml::Model::Serializable)

        raw_hash = raw.is_a?(Hash) ? raw : {}
        model.class.attributes.each_key do |name|
          key = name.to_s
          unless raw_hash.key?(key)
            model.using_default_for(name)
            next
          end

          value = model.public_send(name)
          raw_value = raw_hash[key]
          if value.is_a?(Array)
            value.each_with_index do |item, index|
              preserve_omitted_defaults(item, raw_value[index])
            end
          elsif value.is_a?(Lutaml::Model::Serializable)
            preserve_omitted_defaults(value, raw_value)
          end
        end
      end
    end
  end
end
