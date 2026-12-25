# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A substitution definition: `.. |name| directive:: argument`.
      class SubstitutionDefinition < Base
        attribute :name, :string
        attribute :directive, :string
        attribute :argument, :string
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'name', to: :name
          map 'directive', to: :directive
          map 'argument', to: :argument
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
