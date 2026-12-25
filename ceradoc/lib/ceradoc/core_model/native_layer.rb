# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # The CoreModel hub's native materialization layer: the wire fixups the
    # canonical model needs around the generated lutaml loader.
    #
    # Declared to Ceradoc::Native::LayerCatalog through
    # NATIVE_LAYER_REGISTRATION (see core_model.rb), so the shared
    # {Ceradoc::Native::Materializer} never names a layer's rules.
    module NativeLayer
      DEFINITION_ITEM_TYPE = 'DefinitionItem'
      # Rich-wire fields that carry a DefinitionItem's children alongside
      # the generated mapping's own collections.
      RICH_CHILDREN_FIELDS = %w[term_children definition_children].freeze
      private_constant :DEFINITION_ITEM_TYPE, :RICH_CHILDREN_FIELDS

      module_function

      # Drop the rich-wire child fields before lutaml loads: the generated
      # mappings do not declare them, and {#restore} rebuilds the children
      # from the original wire afterwards.
      def normalize(value)
        case value
        when Array
          value.map { |item| normalize(item) }
        when Hash
          value.each_with_object({}) do |(key, item), out|
            next if RICH_CHILDREN_FIELDS.include?(key)

            out[key] = normalize(item)
          end
        else
          value
        end
      end

      # Rebuild each DefinitionItem's children from the rich wire. A child
      # the wire wrote as a bare string stays a string, exactly as written.
      def restore(model, raw, layer)
        Ceradoc::Native::Materializer.each_model_node(model, raw) do |node, wire|
          next unless wire['type'] == DEFINITION_ITEM_TYPE && node.is_a?(DefinitionItem)

          node.term_children = rich_children(wire['term_children'], layer)
          node.definition_children = rich_children(wire['definition_children'], layer)
        end
        model
      end

      # ---- wire fixups ----

      def rich_children(value, layer)
        Array(value).map { |child| child.is_a?(String) ? child : layer.materialize(child) }
      end
    end
  end
end
