# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One field: `:name: value`, with the value's typed inline children
      # and any indented continuation blocks.
      class Field < Base
        attribute :name, :string
        attribute :value, :string
        attribute :children, Base, collection: true, default: []
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'name', to: :name
          map 'value', to: :value
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
