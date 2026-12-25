# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A field list (`:name: value` lines) — the reStructuredText
      # document-metadata construct (docinfo).
      class FieldList < Base
        attribute :fields, Field, collection: true, default: []

        key_value do
          map 'fields', to: :fields
        end
      end
    end
  end
end
