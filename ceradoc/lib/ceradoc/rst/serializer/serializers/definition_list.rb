# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Definition list: unindented term, indented definitions.
        class DefinitionList < Base
          def serialize(node)
            Array(node.items).map { |item| dispatch(item) }.join("\n")
          end
        end

        class DefinitionTerm < Base
          def serialize(node)
            term = emit_inlines(node.children).empty? ? node.text.to_s : emit_inlines(node.children)
            definitions = Array(node.definitions).map { |definition| dispatch(definition) }
            ([term] + definitions).join("\n")
          end
        end

        class Definition < Base
          def serialize(node)
            indent(emit_blocks(node.blocks))
          end
        end
      end
    end
  end
end
