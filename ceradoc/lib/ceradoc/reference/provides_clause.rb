# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # A clause a node provides: the canonical id paired with the
    # document-local ordered key (the node's anchor id).
    class ProvidesClause < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :clause, :string

      key_value do
        map 'id', to: :id
        map 'clause', to: :clause
      end
    end
  end
end
