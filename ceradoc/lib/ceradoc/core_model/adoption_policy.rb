# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module CoreModel
    # Adoption policy data for the explicit embed resolve pass (#397).
    # The defaults mirror metanorma-standoc's behavior: one embed per
    # document, top-level clause dedup on, docidentifier adopted from
    # the embedded header when the including document has none.
    class AdoptionPolicy < Lutaml::Model::Serializable
      attribute :max_embeds, :integer, default: -> { 1 }
      attribute :dedup_clauses, :boolean, default: -> { true }
      attribute :metadata_keys, :string, collection: true, default: -> { ['docidentifier'] }
    end
  end
end
