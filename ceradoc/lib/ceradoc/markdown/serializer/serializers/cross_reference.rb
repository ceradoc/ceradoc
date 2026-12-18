# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class CrossReference < ElementSerializer
          handles_type ::Ceradoc::Markdown::CrossReference

          def call(element, _ctx)
            "[#{element.text}](##{element.target})"
          end
        end
      end
    end
  end
end
