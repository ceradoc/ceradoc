# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A bullet list (`-`, `*` or `+` markers).
      class BulletList < Base
        attribute :items, ListItem, collection: true, default: []

        key_value do
          map 'items', to: :items
        end
      end
    end
  end
end
