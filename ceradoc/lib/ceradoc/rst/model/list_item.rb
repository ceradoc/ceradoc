# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One bullet/enum item: its inline content plus any nested blocks.
      class ListItem < Base
        attribute :marker, :string
        attribute :text, :string
        attribute :children, Base, collection: true, default: []
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'marker', to: :marker
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
