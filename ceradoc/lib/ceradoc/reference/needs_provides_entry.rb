# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # One node's entry in the document-level needs/provides view.
    class NeedsProvidesEntry < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :needs, Needs
      attribute :provides, Provides

      key_value do
        map 'id', to: :id
        map 'needs', to: :needs
        map 'provides', to: :provides
      end
    end
  end
end
