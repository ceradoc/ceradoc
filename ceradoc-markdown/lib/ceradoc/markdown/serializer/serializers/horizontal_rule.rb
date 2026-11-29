# frozen_string_literal: true

require_relative '../element_serializer'

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class HorizontalRule < ElementSerializer
          handles_type ::Ceradoc::Markdown::HorizontalRule

          def call(_element, _ctx)
            # Always '* * *': unlike '---' it is never read as frontmatter
            # or a setext underline on re-parse, so serialize(parse(T)) is
            # a fixed point even for a leading rule.
            '* * *'
          end
        end
      end
    end
  end
end
