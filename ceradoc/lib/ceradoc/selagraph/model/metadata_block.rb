# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `iso-standard.meta { … }` and the bare `meta { … }` — structured,
      # namespaced metadata. +namespace+ is nil for the document-level block.
      class MetadataBlock < Base
        attribute :namespace, :string
        attribute :entries, ConfigEntry, collection: true
      end
    end
  end
end
