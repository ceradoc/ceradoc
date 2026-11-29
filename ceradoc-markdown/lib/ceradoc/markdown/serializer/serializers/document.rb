# frozen_string_literal: true

require_relative '../element_serializer'

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Document < ElementSerializer
          handles_type ::Ceradoc::Markdown::Document

          def call(element, ctx)
            body = element.blocks.each_with_index.map do |block, i|
              prev = i.positive? && element.blocks[i - 1]
              # One blank line between two lists is a LOOSE list on
              # re-parse, not a break — two lists need a real separator.
              gap = prev.is_a?(Ceradoc::Markdown::List) && block.is_a?(Ceradoc::Markdown::List) ? "\n\n\n" : "\n\n"
              i.zero? ? ctx.serialize(block) : "#{gap}#{ctx.serialize(block)}"
            end.join
            return body unless element.frontmatter && !element.frontmatter.empty?

            "---\n#{element.frontmatter}---\n\n#{body}".strip
          end
        end
      end
    end
  end
end
