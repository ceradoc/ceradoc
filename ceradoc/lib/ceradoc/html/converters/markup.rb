# frozen_string_literal: true

module Ceradoc
  module Html
    module Converters
      class Markup < Base
        def to_ceradoc(node, state = {})
          u_before = unconstrained_before?(node)
          u_after = unconstrained_after?(node)

          leading_ws, trailing_ws =
            extract_leading_trailing_whitespace(node)

          # Wrap whitespace in InlineElement so it can be processed
          leading_whitespace = if leading_ws
                                 Ceradoc::CoreModel::TextElement.new(
                                   content: leading_ws
                                 )
                               end
          trailing_whitespace = if trailing_ws
                                  Ceradoc::CoreModel::TextElement.new(
                                    content: trailing_ws
                                  )
                                end

          content = treat_children_ceradoc(node, state)

          if node_has_ancestor?(node, markup_ancestor_tag_names)
            content
          elsif node.children.empty?
            # Return InlineElement wrapper for whitespace
            if leading_ws
              Ceradoc::CoreModel::TextElement.new(
                content: leading_ws
              )
            end
          else
            u = (u_before && leading_whitespace.nil?) ||
                (u_after && trailing_whitespace.nil?)

            # Separate text strings from InlineElements in content array
            _text_content, nested = extract_text_and_elements(content)

            # The canonical inline shape carries the flat run text in
            # +content+ (every lane's renderer reads it) and the structured
            # inline subtree in +nested_elements+. Filling +content+ from the
            # whole converted child list keeps a styled run from reaching
            # Markdown/HTML as empty delimiters.
            inline_element = Ceradoc::CoreModel::InlineElement.format_type_class(ceradoc_format_type).new(
              content: extract_text_from_content(content),
              nested_elements: nested.empty? ? nil : nested,
              metadata: { unconstrained: u }
            )
            result = [leading_whitespace, inline_element, trailing_whitespace].compact
            result.length == 1 ? result.first : result
          end
        end

        # Extract text content and InlineElements from mixed content array
        def extract_text_and_elements(content)
          return [content, []] unless content.is_a?(Array)

          text_parts = []
          elements = []

          content.each do |item|
            case item
            when String
              text_parts << item
            when Ceradoc::CoreModel::InlineElement
              elements << item
            when Ceradoc::CoreModel::Base
              # For other block types, convert to text
              text_parts << extract_text_from_model(item)
            else
              text_parts << item.to_s
            end
          end

          [text_parts.join, elements]
        end

        # Extract text from a CoreModel object via the shared
        # CoreModel::InlineContent helper. Kept as a thin wrapper so
        # callers in Markup can pass single elements without wrapping.
        def extract_text_from_model(model)
          Ceradoc::CoreModel::InlineContent.text_of(model)
        end

        # Subclasses should override this to return the format type
        def ceradoc_format_type
          'text'
        end
      end
    end
  end
end
