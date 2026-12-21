# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL group of controls.
    class Group < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :title, :string
      attribute :props, Property, collection: true
      attribute :controls, Control, collection: true
      attribute :groups, Group, collection: true
      attribute :parts, Part, collection: true

      key_value do
        root 'group'
        map 'id', to: :id
        map 'title', to: :title
        map 'props', to: :props
        map 'controls', to: :controls
        map 'groups', to: :groups
        map 'parts', to: :parts
      end

      xml do
        element 'group'
        map_attribute 'id', to: :id
        map_element 'title', to: :title
        map_element 'prop', to: :props
        map_element 'control', to: :controls
        map_element 'group', to: :groups
        map_element 'part', to: :parts
      end
    end
  end
end
