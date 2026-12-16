# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      module ElementTransformers
        # Owns the recursive re-parse that recognises nested inline marks
        # (Bug 16B). The re-parse re-enters the full inline pipeline:
        #
        #   transform_inline → parse_nested_inline_children
        #     → ToCoreModel.parse_and_transform_inline
        #       → InlineTransformVisitor.visit
        #         → ToCoreModel.transform
        #           → transform_inline (cycle)
        #
        # The cycle terminates when the mark's content has no further
        # inline-mark characters — the parser produces only flat text,
        # `parse_nested_inline_children` returns `[]`, and the mark
        # keeps its flat content shape.
        #
        # Realistic nesting is 2–3 levels. Pathological input
        # (`*****…*****` with hundreds of levels) raises
        # `SystemStackError` naturally — that's Ruby's contract, not a
        # bespoke guard.
        class InlineTransformer
          POSITIONAL_ATTRIBUTE = 'positional'

          class << self
            def transform_inline(inline, format_type)
              klass = Ceradoc::CoreModel::InlineElement.format_type_class(format_type)
              raw_content = ToCoreModel.extract_text_content(inline.content)

              # Recursively parse the mark's content to recognise nested
              # inline marks (Bug 16B). Only populate `children` when the
              # parser found real nested marks — flat marks keep children
              # empty, and the Mirror handler's `build_simple_mark` falls
              # back to the `content` string. Saves one TextContent
              # allocation per flat mark (the common case).
              children = parse_nested_inline_children(raw_content)

              kwargs = { content: raw_content, source_line: inline.source_line }
              kwargs[:children] = children if children.any?
              constraint = recorded_constraint(inline)
              kwargs[:constraint] = constraint if constraint
              klass.new(**kwargs)
            end

            # AsciiDoc mark models carry `unconstrained` when the grammar
            # distinguished the marker spelling; record it on the
            # CoreModel element so serialization can honor the original
            # spelling instead of re-guessing (#332).
            def recorded_constraint(inline)
              return nil unless inline.class.attributes.key?(:unconstrained)

              inline.unconstrained ? 'unconstrained' : 'constrained'
            end

            # Re-parse a mark's raw content string through the inline
            # parser. Returns the list of CoreModel children when the
            # content contains nested inline marks; returns [] when
            # the content is plain text (no nested marks to preserve).
            # The empty return is the recursion terminator.
            def parse_nested_inline_children(text)
              return [] if text.nil? || text.to_s.empty?

              parsed = ToCoreModel.parse_and_transform_inline(text.to_s)
              return [] unless parsed.is_a?(Array)

              has_marks = parsed.any? do |child|
                child.is_a?(Ceradoc::CoreModel::InlineElement)
              end
              has_marks ? parsed : []
            end

            def transform_inline_text(inline, format_type)
              klass = Ceradoc::CoreModel::InlineElement.format_type_class(format_type)
              klass.new(
                content: inline.text.to_s,
                source_line: inline.source_line
              )
            end

            def transform_inline_footnote(footnote)
              parsed = ToCoreModel.parse_and_transform_inline(footnote.text.to_s)
              if parsed.is_a?(Array)
                content = ToCoreModel.extract_text_content(parsed)
                children = parsed
              else
                content = parsed.to_s
                children = []
              end
              Ceradoc::CoreModel::FootnoteElement.new(
                target: footnote.id,
                content: content,
                children: children,
                source_line: footnote.source_line
              )
            end

            def transform_link(link)
              Ceradoc::CoreModel::LinkElement.new(
                target: link.path,
                content: link.name || link.path,
                source_line: link.source_line
              )
            end

            def transform_cross_reference(xref)
              Ceradoc::CoreModel::CrossReferenceElement.new(
                target: xref.href,
                content: xref.args&.first || xref.href,
                source_line: xref.source_line
              )
            end

            def transform_stem(stem)
              Ceradoc::CoreModel::StemElement.new(
                content: stem.content,
                stem_type: stem.type || 'stem',
                source_line: stem.source_line
              )
            end

            # Correspondence-table hooks (#387): the former inline
            # registration lambdas as named dispatch targets.
            def transform_attribute_reference(reference)
              name = reference.name.to_s
              Ceradoc::CoreModel::InlineElement.new(
                format_type: 'attribute_reference',
                target: name,
                content: "{#{name}}"
              )
            end

            def transform_passthrough(passthrough)
              Ceradoc::CoreModel::RawInlineElement.new(
                content: passthrough.content.to_s
              )
            end

            # Inline hard break — distinct from the structural Model::LineBreak
            # (paragraph-separator blank lines, dropped at the CoreModel
            # boundary). Hard breaks are semantic and round-trip as
            # CoreModel::HardLineBreakElement so HTML/Markdown renderers can
            # map them to <br>.
            def transform_hard_line_break(_hard_line_break)
              Ceradoc::CoreModel::HardLineBreakElement.new(content: '')
            end

            # Styled inline span (`[smallcap]#text#`): the attribute list
            # rides on the CoreModel element's generic attribute bag —
            # positional entries under the reserved name `positional`,
            # named entries under their own names (one ElementAttribute per
            # value so multi-value attributes survive). FromCoreModel
            # rebuilds the AttributeList from that bag.
            def transform_span(span)
              kwargs = {
                content: span.text.to_s,
                source_line: span.source_line
              }
              constraint = recorded_constraint(span)
              kwargs[:constraint] = constraint if constraint
              entries = span_attribute_entries(span.attributes)
              kwargs[:element_attributes] = entries unless entries.empty?
              Ceradoc::CoreModel::SpanElement.new(**kwargs)
            end

            def span_attribute_entries(attributes)
              return [] unless attributes

              positional = Array(attributes.positional).map do |entry|
                Ceradoc::CoreModel::ElementAttribute.new(
                  name: POSITIONAL_ATTRIBUTE, value: entry.value.to_s
                )
              end
              named = Array(attributes.named).flat_map do |entry|
                Array(entry.value).map do |value|
                  Ceradoc::CoreModel::ElementAttribute.new(
                    name: entry.name.to_s, value: value.to_s
                  )
                end
              end
              positional + named
            end
          end
        end
      end
    end
  end
end
