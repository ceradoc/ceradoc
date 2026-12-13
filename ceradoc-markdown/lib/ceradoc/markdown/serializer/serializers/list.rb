# frozen_string_literal: true

require_relative '../element_serializer'

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class List < ElementSerializer
          handles_type ::Ceradoc::Markdown::List

          def call(element, _ctx)
            marker = element.ordered ? '1.' : '-'
            element.items.flat_map do |item|
              lines = [render_item(item, marker, _ctx)]
              lines += call(item.sublist, _ctx).split("\n").map { |l| "    #{l}" } if item.sublist
              lines
            end.join("\n")
          end

          private

          # Continuation lines of an item whose text spans source lines
          # indent under the marker, or the re-parse reads them as lazy
          # continuations with their leading whitespace stripped — the
          # model would lose the line's indent every cycle.
          def render_item(item, marker, ctx)
            text = serialize_item_text(item, ctx)
            lines = text.split("\n", -1)
            first = lines.shift.to_s
            head = if item.checked == true
                     "- [x] #{first.sub(/^- \[[ x]\] /, '')}"
                   elsif item.checked == false
                     "- [ ] #{first.sub(/^- \[[ x]\] /, '')}"
                   else
                     "#{marker} #{first}"
                   end
            return head if lines.empty?

            ([head] + lines.map { |l| l.empty? ? '' : "    #{l}" }).join("\n")
          end

          def serialize_item_text(item, ctx)
            return item.text.to_s unless item.children.any?

            ctx.serialize_inline_join(item.children)
          end
        end
      end
    end
  end
end
