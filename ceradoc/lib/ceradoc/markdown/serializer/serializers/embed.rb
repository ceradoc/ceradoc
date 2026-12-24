# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Embed < ElementSerializer
          handles_type ::Ceradoc::Markdown::Embed

          def call(element, _ctx)
            "embed::#{element.target}[#{element.raw_options}]"
          end
        end
      end
    end
  end
end
