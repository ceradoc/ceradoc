# frozen_string_literal: true

require_relative '../element_serializer'

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Footnote < ElementSerializer
          handles_type ::Ceradoc::Markdown::Footnote

          def call(element, _ctx)
            # Continuation lines need the 4-space indent to re-parse as
            # part of the definition rather than as separate blocks.
            content = element.content.to_s
            indented = content.lines.map.with_index { |line, i| i.zero? ? line : "    #{line}" }.join
            "[^#{element.id}]: #{indented}"
          end
        end
      end
    end
  end
end
