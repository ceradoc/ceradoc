# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Heading < ElementSerializer
          handles_type ::Ceradoc::Markdown::Heading

          def call(element, _ctx)
            "#{'#' * element.level} #{element.text}"
          end
        end
      end
    end
  end
end
