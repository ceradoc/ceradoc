# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Math < ElementSerializer
          handles_type ::Ceradoc::Markdown::Math

          def call(element, _ctx)
            if element.inline?
              "$$#{element.content}$$"
            else
              "$$\n#{element.content}\n$$"
            end
          end
        end
      end
    end
  end
end
