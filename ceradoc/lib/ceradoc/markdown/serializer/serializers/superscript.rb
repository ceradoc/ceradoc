# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Superscript < ElementSerializer
          handles_type ::Ceradoc::Markdown::Superscript

          def call(element, _ctx)
            "<sup>#{element.text}</sup>"
          end
        end
      end
    end
  end
end
