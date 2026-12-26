# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Inline markup.
        class Inline < Base
          def serialize(node)
            node.text.to_s
          end
        end

        # Text: markup characters are backslash-escaped so the parser reads
        # them back as literal text instead of opening inline markup.
        class Text < Inline
          # Every character that can start an inline construct in the RST
          # grammar: the escape itself, a backtick (literal, interpreted,
          # reference), a star (emphasis, strong), a bar (substitution
          # reference) and a bracket (footnote/citation reference).
          MARKUP = Regexp.union('\\', '`', '*', '|', '[').freeze

          def serialize(node)
            node.text.to_s.gsub(MARKUP) { |char| "\\#{char}" }
          end
        end

        # `*emphasis*`
        class Emphasis < Inline
          def serialize(node)
            "*#{emit_inlines(node.children)}*"
          end
        end

        # `**strong**`
        class Strong < Inline
          def serialize(node)
            "**#{emit_inlines(node.children)}**"
          end
        end

        # ``` ``literal`` ```
        class Literal < Inline
          def serialize(node)
            "``#{node.text}``"
          end
        end

        # `` `text` `` or `` :role:`text` ``
        class InterpretedText < Inline
          def serialize(node)
            text = inline_text(node)
            node.role.to_s.empty? ? "`#{text}`" : ":#{node.role}:`#{text}`"
          end

          private

          # The grammar captures interpreted-text content literally (no
          # escape processing), so the source spelling is what round-trips.
          def inline_text(node)
            text = node.text.to_s
            text.empty? ? emit_inlines(node.children) : text
          end
        end

        # `` `text <uri>`_ ``, `` `text`_ `` or the anonymous `` `text`__ ``.
        class Reference < Inline
          def serialize(node)
            text = inline_text(node)
            return "`#{text.strip} <#{node.target}>`_" if node.target
            return "`#{text}`__" if node.anonymous

            "`#{text}`_"
          end

          private

          def inline_text(node)
            text = node.text.to_s
            text.empty? ? emit_inlines(node.children) : text
          end
        end

        # `[1]_` / `[*]_` / `[#note]_`
        class FootnoteReference < Inline
          def serialize(node)
            "[#{node.label}]_"
          end
        end

        # `[CIT2001]_`
        class CitationReference < Inline
          def serialize(node)
            "[#{node.label}]_"
          end
        end

        # `|name|`
        class SubstitutionReference < Inline
          def serialize(node)
            "|#{node.name}|"
          end
        end

        # `` _`name` ``
        class InlineTarget < Inline
          def serialize(node)
            "_`#{node.name}`"
          end
        end
      end
    end
  end
end
