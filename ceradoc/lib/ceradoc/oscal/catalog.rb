# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL catalog root.
    class Catalog < Lutaml::Model::Serializable
      attribute :uuid, :string
      attribute :metadata, Metadata
      attribute :groups, Group, collection: true
      attribute :controls, Control, collection: true

      key_value do
        root 'catalog'
        map 'uuid', to: :uuid
        map 'metadata', to: :metadata
        map 'groups', to: :groups
        map 'controls', to: :controls
      end

      xml do
        element 'catalog'
        map_attribute 'uuid', to: :uuid
        map_element 'metadata', to: :metadata
        map_element 'group', to: :groups
        map_element 'control', to: :controls
      end
    end
  end
end
