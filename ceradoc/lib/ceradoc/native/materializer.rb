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
    #
    # Which format's wire this is, how its nodes name their model classes,
    # and which fixups it needs around the generated loader all belong to
    # the format: each one declares a {Layer} through {LayerCatalog}, so
    # nothing here names a format (#610).
    module Materializer
      module_function

      # Parse wire JSON text and materialize the model tree for +layer+.
      #
      # @param layer [Symbol, String] a name declared in {LayerCatalog}
      # @param text [String] the engine's wire JSON
      # @return [Object] the model tree the layer's root class builds
      # @raise [ArgumentError] when +layer+ is not declared
      def from_json(layer, text)
        entry = LayerCatalog.fetch(layer)
        original = JSON.parse(text)
        raw = entry.normalize(original)
        model = entry.root_class(raw).from_hash(prepare_model_hash(raw, entry))
        preserve_omitted_defaults(model, raw)
        entry.restore(model, original)
      end

      # Load one raw node of +layer+ as a model object. A layer's restore
      # hook uses this for wire subtrees the generated loader cannot reach
      # (see {Layer#materialize}).
      def materialize_node(layer, raw)
        normalized = layer.normalize(raw)
        node = layer.root_class(normalized).from_hash(normalized)
        preserve_omitted_defaults(node, normalized)
        node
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
          klass = layer.node_class(value)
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

      # Walk the loaded model tree paired with the wire subtree it came
      # from, yielding every (model node, raw wire node) pair in document
      # order. A layer's restore hook matches on its own node types here
      # instead of re-implementing the walk.
      def each_model_node(model, raw, &)
        return unless model.is_a?(Lutaml::Model::Serializable) && raw.is_a?(Hash)

        yield(model, raw)
        model.class.attributes.each_key do |name|
          value = model.public_send(name)
          raw_value = raw[name.to_s]
          if value.is_a?(Array)
            value.each_with_index do |item, index|
              each_model_node(item, raw_value.is_a?(Array) ? raw_value[index] : nil, &)
            end
          elsif value.is_a?(Lutaml::Model::Serializable)
            each_model_node(value, raw_value, &)
          end
        end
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
