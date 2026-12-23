# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Emphasis < ElementSerializer
          handles_type ::Ceradoc::Markdown::Emphasis

          def call(element, _ctx)
            "*#{Escaping.escape_stars(element.text.to_s)}*"
          end
        end
      end
    end
  end
end
