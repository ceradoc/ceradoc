# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Document: optional promoted title, then the top-level blocks.
        class Document < Base
          def serialize(node)
            parts = []
            title = node.title
            parts << dispatch(title) if title
            parts << emit_blocks(node.blocks) unless Array(node.blocks).empty?
            "#{parts.join("\n\n")}\n"
          end
        end
      end
    end
  end
end
