# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A `[bibliography]` section's entry run.
      class Bibliography < Base
        attribute :entries, BibliographyEntry, collection: true
      end
    end
  end
end
