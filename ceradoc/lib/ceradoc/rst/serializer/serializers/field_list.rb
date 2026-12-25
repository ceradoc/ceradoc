# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Field list: the document-metadata construct.
        class FieldList < Base
          def serialize(node)
            Array(node.fields).map { |field| dispatch(field) }.join("\n")
          end
        end

        class Field < Base
          def serialize(node)
            lines = [":#{node.name}: #{node.value}".strip]
            body = emit_blocks(node.blocks)
            lines.push('', indent(body)) unless body.empty?
            lines.join("\n")
          end
        end
      end
    end
  end
end
