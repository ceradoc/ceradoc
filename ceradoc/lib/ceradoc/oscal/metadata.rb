# frozen_string_literal: true

module Ceradoc
  module Oscal
    # OSCAL catalog metadata.
    class Metadata < Lutaml::Model::Serializable
      attribute :title, :string
      attribute :published, :string
      attribute :last_modified, :string
      attribute :version, :string
      attribute :oscal_version, :string
      attribute :remarks, :string

      key_value do
        root 'metadata'
        map 'title', to: :title
        map 'published', to: :published
        map 'last-modified', to: :last_modified
        map 'version', to: :version
        map 'oscal-version', to: :oscal_version
        map 'remarks', to: :remarks
      end

      xml do
        element 'metadata'
        map_element 'title', to: :title
        map_element 'published', to: :published
        map_element 'last-modified', to: :last_modified
        map_element 'version', to: :version
        map_element 'oscal-version', to: :oscal_version
        map_element 'remarks', to: :remarks
      end
    end
  end
end
