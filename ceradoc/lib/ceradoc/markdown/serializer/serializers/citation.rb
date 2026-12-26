# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      module Serializers
        class Citation < ElementSerializer
          handles_type ::Ceradoc::Markdown::Citation

          def call(element, _ctx)
            Ceradoc::CitationSyntax.format(element.keys, element.locator,
                                           element.prefix, element.suffix)
          end
        end
      end
    end
  end
end
