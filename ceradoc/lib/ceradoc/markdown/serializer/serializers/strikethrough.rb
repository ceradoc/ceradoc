# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Strikethrough < ElementSerializer
          handles_type ::Ceradoc::Markdown::Strikethrough

          def call(element, _ctx)
            "~~#{element.text}~~"
          end
        end
      end
    end
  end
end
