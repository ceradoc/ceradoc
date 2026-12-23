# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Code < ElementSerializer
          handles_type ::Ceradoc::Markdown::Code

          def call(element, _ctx)
            Escaping.code_span(element.text.to_s)
          end
        end
      end
    end
  end
end
