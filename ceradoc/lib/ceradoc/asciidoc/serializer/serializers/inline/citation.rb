# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        module Inline
          # Serializer for inline citation macros.
          class Citation < Base
            def to_adoc(model, _options = {})
              Ceradoc::CitationSyntax.format(model.keys, model.locator,
                                             model.prefix, model.suffix)
            end
          end
        end

        ElementRegistry.register(Ceradoc::AsciiDoc::Model::Inline::Citation,
                                 Inline::Citation)
      end
    end
  end
end
