# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Subscript < ElementSerializer
          handles_type ::Ceradoc::Markdown::Subscript

          def call(element, _ctx)
            "<sub>#{element.text}</sub>"
          end
        end
      end
    end
  end
end
