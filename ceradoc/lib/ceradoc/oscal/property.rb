# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL property (`prop`) entry.
    class Property < Lutaml::Model::Serializable
      attribute :name, :string
      attribute :value, :string

      key_value do
        root 'property'
        map 'name', to: :name
        map 'value', to: :value
      end

      xml do
        element 'prop'
        map_attribute 'name', to: :name
        map_attribute 'value', to: :value
      end
    end
  end
end
