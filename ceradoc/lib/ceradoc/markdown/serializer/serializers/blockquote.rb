# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Blockquote < ElementSerializer
          handles_type ::Ceradoc::Markdown::Blockquote

          def call(element, _ctx)
            element.content.to_s.lines.map { |line| "> #{line}" }.join
          end
        end
      end
    end
  end
end
