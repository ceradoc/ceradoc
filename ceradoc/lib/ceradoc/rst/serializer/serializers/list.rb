# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Bullet list.
        class BulletList < Base
          def serialize(node)
            Array(node.items).map { |item| dispatch(item) }.join("\n")
          end
        end

        # Enumerated list: the enumerator family comes from the recorded
        # first marker, the numbering restarts at 1.
        class EnumeratedList < Base
          AUTO = '#.'

          def serialize(node)
            Array(node.items).each_with_index.map do |item, index|
              item.marker = enumerator(node, index)
              dispatch(item)
            end.join("\n")
          end

          private

          def enumerator(node, index)
            pattern = node.enumerator || AUTO
            return pattern if pattern.start_with?('#')

            suffix = pattern.end_with?(')') ? ')' : '.'
            body = pattern[/\A[0-9a-zA-Z]*/]
            "#{number(body, index)}#{suffix}"
          end

          def number(body, index)
            case body
            when /\A\d+\z/ then (body.to_i + index).to_s
            when /\A[a-z]\z/ then (body.ord + index).chr
            when /\A[A-Z]\z/ then (body.ord + index).chr
            else (index + 1).to_s
            end
          end
        end

        # List item: `marker text`, nested blocks indented under it.
        class ListItem < Base
          def serialize(node)
            marker = node.marker || '-'
            lines = ["#{marker} #{inline(node)}"]
            body = emit_blocks(node.blocks)
            lines.push('', indent(body)) unless body.empty?
            lines.join("\n")
          end

          private

          def inline(node)
            emit_inlines(node.children).empty? ? node.text.to_s : emit_inlines(node.children)
          end
        end
      end
    end
  end
end
