# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class DefinitionList < ElementSerializer
          handles_type ::Ceradoc::Markdown::DefinitionList

          def call(element, ctx)
            Strategies::DefinitionList::Registry.render(element, ctx)
          end
        end
      end
    end
  end
end
