# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      module Serializers
        class BibliographyEntry < Base
          def to_adoc(model, _options = {})
            text = serialize_children(model.ref_text) if model.ref_text
            adoc = "* [[[#{model.anchor_name}"
            adoc << ",#{model.document_id}" if model.document_id
            adoc << ']]]'
            if model.ref_text && !text.to_s.empty?
              adoc << ', '
              adoc << text.to_s
            end
            adoc << (model.line_break || "\n")
            adoc
          end
        end
      end

      # Self-register this serializer
      ElementRegistry.register(Ceradoc::AsciiDoc::Model::BibliographyEntry, Serializers::BibliographyEntry)
    end
  end
end
