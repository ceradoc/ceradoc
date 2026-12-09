# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        class Embed < Base
          def to_adoc(model, _options = {})
            attrs = model.attributes.to_adoc(show_empty: true)
            "embed::#{model.path}#{attrs}#{model.line_break}"
          end
        end
      end

      # Self-register this serializer
      ElementRegistry.register(Ceradoc::AsciiDoc::Model::Embed, Serializers::Embed)
    end
  end
end
