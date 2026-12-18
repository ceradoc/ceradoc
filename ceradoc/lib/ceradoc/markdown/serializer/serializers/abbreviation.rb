# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Abbreviation < ElementSerializer
          handles_type ::Ceradoc::Markdown::Abbreviation

          def call(element, _ctx)
            "*[#{element.term}]: #{element.definition}"
          end
        end
      end
    end
  end
end
