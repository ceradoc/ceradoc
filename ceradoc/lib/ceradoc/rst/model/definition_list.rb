# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A definition list: unindented terms each followed by an indented
      # definition body.
      class DefinitionList < Base
        attribute :items, DefinitionTerm, collection: true, default: []

        key_value do
          map 'items', to: :items
        end
      end
    end
  end
end
