# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL control part.
    class Part < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :name, :string
      attribute :prose, :string
      attribute :props, Property, collection: true
      attribute :parts, Part, collection: true

      key_value do
        root 'part'
        map 'id', to: :id
        map 'name', to: :name
        map 'prose', to: :prose
        map 'props', to: :props
        map 'parts', to: :parts
      end

      xml do
        element 'part'
        map_attribute 'id', to: :id
        map_attribute 'name', to: :name
        map_element 'prose', to: :prose
        map_element 'prop', to: :props
        map_element 'part', to: :parts
      end
    end
  end
end
