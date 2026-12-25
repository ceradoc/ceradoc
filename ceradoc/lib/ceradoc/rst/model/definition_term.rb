# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A definition-list term with its indented definitions.
      class DefinitionTerm < Base
        attribute :text, :string
        attribute :children, Base, collection: true, default: []
        attribute :definitions, Definition, collection: true, default: []

        key_value do
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'definitions', to: :definitions
        end
      end
    end
  end
end
