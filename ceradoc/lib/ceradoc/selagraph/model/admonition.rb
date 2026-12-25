# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `NOTE: …`, `CAUTION: …`, `WARNING: …` — an admonition line.
      class Admonition < Base
        attribute :admonition_type, :string
        attribute :text, :string
        attribute :inlines, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
