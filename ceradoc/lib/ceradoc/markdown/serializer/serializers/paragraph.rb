# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Paragraph < ElementSerializer
          handles_type ::Ceradoc::Markdown::Paragraph

          def call(element, ctx)
            children = element.children
            return element.text.to_s if children.empty?

            out = +''
            children.each_with_index do |child, idx|
              out << if child.is_a?(::Ceradoc::Markdown::Text)
                       Escaping.escape_boundary_stars(
                         child.content.to_s,
                         escape_leading: idx.positive? && emphasis?(children[idx - 1]),
                         escape_trailing: emphasis?(children[idx + 1])
                       )
                     else
                       ctx.serialize_inline(child)
                     end
            end
            out
          end

          private

          def emphasis?(child)
            child.is_a?(::Ceradoc::Markdown::Emphasis) ||
              child.is_a?(::Ceradoc::Markdown::Strong)
          end
        end
      end
    end
  end
end
