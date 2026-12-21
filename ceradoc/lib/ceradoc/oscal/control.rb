# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL control.
    class Control < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :title, :string
      attribute :props, Property, collection: true
      attribute :parts, Part, collection: true
      attribute :controls, Control, collection: true

      key_value do
        root 'control'
        map 'id', to: :id
        map 'title', to: :title
        map 'props', to: :props
        map 'parts', to: :parts
        map 'controls', to: :controls
      end

      xml do
        element 'control'
        map_attribute 'id', to: :id
        map_attribute 'title', to: :title
        map_element 'prop', to: :props
        map_element 'part', to: :parts
        map_element 'control', to: :controls
      end
    end
  end
end
