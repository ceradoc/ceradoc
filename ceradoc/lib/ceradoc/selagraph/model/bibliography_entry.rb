# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `* [[[iso7301,ISO 7301:2011]]], _Rice -- Specification_` — one
      # bibliography entry.
      class BibliographyEntry < Base
        attribute :anchor_name, :string
        attribute :document_id, :string
        attribute :ref_text, :string
        attribute :inlines, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
