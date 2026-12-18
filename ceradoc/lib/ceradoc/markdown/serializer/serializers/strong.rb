# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Strong < ElementSerializer
          handles_type ::Ceradoc::Markdown::Strong

          def call(element, _ctx)
            "**#{element.text}**"
          end
        end
      end
    end
  end
end
