# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Highlight < ElementSerializer
          handles_type ::Ceradoc::Markdown::Highlight

          def call(element, _ctx)
            "==#{element.text}=="
          end
        end
      end
    end
  end
end
