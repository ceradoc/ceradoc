# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Line block: one `|` per preserved line break.
        class LineBlock < Base
          def serialize(node)
            Array(node.lines).map { |line| dispatch(line) }.join("\n")
          end
        end

        class LineBlockLine < Base
          def serialize(node)
            text = emit_inlines(node.children).empty? ? node.text.to_s : emit_inlines(node.children)
            "#{' ' * node.indent.to_i}| #{text}".strip
          end
        end
      end
    end
  end
end
