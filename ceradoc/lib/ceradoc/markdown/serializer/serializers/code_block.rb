# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class CodeBlock < ElementSerializer
          handles_type ::Ceradoc::Markdown::CodeBlock

          def call(element, _ctx)
            "```#{element.language}\n#{element.code}\n```"
          end
        end
      end
    end
  end
end
