# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    # The AsciiDoc native materialization layer: the wire fixups this
    # format needs around the generated lutaml loader.
    #
    # Declared to Ceradoc::Native::LayerCatalog through
    # NATIVE_LAYER_REGISTRATION (see asciidoc.rb), so the shared
    # {Ceradoc::Native::Materializer} never names a format.
    module NativeLayer
      TEXT_ELEMENT_MODEL = 'TextElement'
      TABLE_CELL_MODEL = 'TableCell'
      private_constant :TEXT_ELEMENT_MODEL, :TABLE_CELL_MODEL

      module_function

      # The AsciiDoc wire keeps plain table-cell runs as strings, while
      # TableCell.content is a polymorphic Base collection: wrap them as
      # TextElement records before lutaml loads.
      def normalize(value)
        case value
        when Array
          value.map { |item| normalize(item) }
        when Hash
          wrap_cell_text(value.transform_values { |item| normalize(item) })
        else
          value
        end
      end

      # `TableCell.content` is a polymorphic collection that accepts plain
      # strings from Ruby constructors, but lutaml's from_hash casts them
      # strictly. Restore the original literal string runs after loading so
      # table-cell serialization matches the source model.
      def restore(model, raw, _layer)
        Ceradoc::Native::Materializer.each_model_node(model, raw) do |node, wire|
          next unless wire['model'] == TABLE_CELL_MODEL && node.is_a?(Model::TableCell)

          restore_cell_strings(node, wire['content'])
        end
        model
      end

      # ---- wire fixups ----

      def wrap_cell_text(hash)
        return hash unless hash['model'] == TABLE_CELL_MODEL && hash['content'].is_a?(Array)

        hash.merge('content' => hash['content'].map { |item| text_element(item) })
      end

      def text_element(item)
        return item unless item.is_a?(String)

        { 'model' => TEXT_ELEMENT_MODEL, 'content' => [item], 'line_break' => '' }
      end

      def restore_cell_strings(cell, values)
        return unless values.is_a?(Array) && values.any?(String)

        loaded = Array(cell.content)
        cell.content = values.each_with_index.map do |item, index|
          item.is_a?(String) ? item : loaded[index]
        end
      end
    end
  end
end
