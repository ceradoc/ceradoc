# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # PINNED-ENGINE WORKAROUND — temporary, and tracked by the engine pin.
      #
      # The ceradoc-rs revision this gem pins writes a table cell's content
      # verbatim: a literal `|` inside the text is emitted unescaped, so on
      # re-parse it is read as the cell delimiter and the table splits into
      # different cells. AsciiDoc escapes its active table delimiter with a
      # backslash (`\|`); the parser consumes that escape — CoreModel stores
      # the semantic text, as it should — so the serializer has to restore it.
      #
      # Until the pinned engine escapes the cell delimiter itself, this lane
      # escapes every unescaped pipe in the text attributes inside a
      # CoreModel table cell. The rewrite is copy-on-write, so the caller's
      # tree is never mutated (same contract as {EngineDegradation}).
      #
      # DELETE this module, its two transform call sites
      # ({Ceradoc::AsciiDoc.serialize} and {FromCoreModel.transform}) and
      # the Pipeline.convert fast-path guard once the pinned engine escapes
      # table cell content.
      module TableCellEscaping
        # CoreModel attributes that carry cell text. Only these are read
        # outside the model-typed walk: reading any other attribute can
        # have side effects (see {EngineDegradation.model_typed?}).
        TEXT_ATTRIBUTES = %i[content text title].freeze
        private_constant :TEXT_ATTRIBUTES

        module_function

        # @param root [Ceradoc::CoreModel::Base]
        # @return [Ceradoc::CoreModel::Base] the same tree with pipes escaped
        #   in table-cell text; the original object when nothing changed
        def apply(root)
          rewrite(root, false)
        end

        def rewrite(node, in_cell)
          return node unless node.is_a?(Ceradoc::CoreModel::Base)

          in_cell ||= node.is_a?(Ceradoc::CoreModel::TableCell)
          overrides = {}
          node.class.attributes.each do |name, attribute|
            value = nil
            rewritten =
              if model_typed?(attribute)
                value = node.public_send(name)
                rewrite_value(value, in_cell)
              elsif in_cell && TEXT_ATTRIBUTES.include?(name)
                value = node.public_send(name)
                escape(value)
              else
                next
              end
            overrides[name] = rewritten unless rewritten.equal?(value)
          end
          rebuild(node, overrides)
        end

        def rewrite_value(value, in_cell)
          case value
          when Array
            rewritten = value.map { |item| rewrite_value(item, in_cell) }
            unchanged?(rewritten, value) ? value : rewritten
          when Ceradoc::CoreModel::Base
            rewrite(value, in_cell)
          else
            value
          end
        end

        def escape(value)
          return value unless value.is_a?(String) && value.include?('|')

          escaped = value.gsub(/(?<!\\)\|/) { '\\|' }
          escaped == value ? value : escaped
        end

        # Only model-typed attributes can hold a table cell or its text
        # children. Reading non-model attributes is skipped on purpose:
        # +edges+ derives and caches itself on read (EdgeCarrier).
        def model_typed?(attribute)
          type = attribute.type
          type.is_a?(Class) && type <= Ceradoc::CoreModel::Base
        end

        def rebuild(node, overrides)
          return node if overrides.empty?

          node.dup.tap do |copy|
            overrides.each { |name, value| copy.public_send("#{name}=", value) }
          end
        end

        def unchanged?(rewritten, original)
          rewritten.each_with_index.all? { |item, index| item.equal?(original[index]) }
        end
      end
    end
  end
end
