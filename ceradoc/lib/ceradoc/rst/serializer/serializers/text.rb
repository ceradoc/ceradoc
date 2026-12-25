# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Paragraph: inline content on one line.
        class Paragraph < Base
          def serialize(node)
            emit_inlines(node.children).empty? ? node.text.to_s : emit_inlines(node.children)
          end
        end

        # Transition: four or more adornment characters.
        class Transition < Base
          def serialize(node)
            (node.adornment || '-') * 4
          end
        end

        # Comment: `.. text`, with any body indented under it.
        class Comment < Base
          def serialize(node)
            body = emit_blocks(node.blocks)
            lines = [".. #{node.text}".strip]
            lines.push('', indent(body)) unless body.empty?
            lines.join("\n")
          end
        end

        # A block carried verbatim from the source.
        class RawBlock < Base
          def serialize(node)
            node.content.to_s
          end
        end

        # Block quote: the whole body indented one level.
        class BlockQuote < Base
          def serialize(node)
            indent(emit_blocks(node.blocks))
          end
        end

        # Literal block and doctest block: verbatim, indented one level.
        class LiteralBlock < Base
          def serialize(node)
            return directive_form(node) if node.directive

            literal_form(node.content)
          end

          private

          # A bare `::` line owns the indented block that follows it.
          def literal_form(content)
            return '' if content.to_s.empty?

            "::\n\n#{indent(content.to_s)}"
          end

          # A `.. code:: language` / `.. parsed-literal::` body.
          def directive_form(node)
            name = node.directive
            head = node.language.to_s.empty? ? ".. #{name}::" : ".. #{name}:: #{node.language}"
            return head if node.content.to_s.empty?

            "#{head}\n\n#{indent(node.content.to_s)}"
          end
        end

        class DoctestBlock < Base
          def serialize(node)
            node.content.to_s
          end
        end
      end
    end
  end
end
