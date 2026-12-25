# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # Interpreted text: `` `text` ``, optionally with an explicit role
      # (`` :role:`text` ``).
      class InterpretedText < Base
        attribute :role, :string
        attribute :text, :string
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'role', to: :role
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
