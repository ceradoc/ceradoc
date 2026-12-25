# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # An enumerated list. `enumerator` records the first item's literal
      # marker (`1.`, `a)`, `#.`) so serialization reproduces the
      # enumerator family the source used.
      class EnumeratedList < Base
        attribute :enumerator, :string
        attribute :items, ListItem, collection: true, default: []

        key_value do
          map 'enumerator', to: :enumerator
          map 'items', to: :items
        end
      end
    end
  end
end
