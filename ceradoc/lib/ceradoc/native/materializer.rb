# frozen_string_literal: true

require 'json'
require 'lutaml/model'

module Ceradoc
  module Native
    # Materializes the native engine's wire JSON back into Ruby model
    # objects through the lutaml-model generated mappings (#543).
    #
    # The wire carries the explicit parse shape, while lutaml-model's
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
        root = ROOTS.fetch(layer.to_s) do
          raise ArgumentError, "unknown materializer layer #{layer.inspect}"
        end
        raw = JSON.parse(text)
        model = Object.const_get(root).from_hash(raw)
        preserve_omitted_defaults(model, raw)
        model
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
