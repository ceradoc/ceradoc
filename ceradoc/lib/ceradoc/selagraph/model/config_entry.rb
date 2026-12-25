# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One entry of a named brace block. `key: value` fills +value+;
      # `key { … }` and `key:` followed by a more-indented run both fill
      # +entries+ — the corpus uses both spellings for the same nesting.
      class ConfigEntry < Base
        attribute :key, :string
        attribute :value, :string
        attribute :entries, ConfigEntry, collection: true
      end
    end
  end
end
