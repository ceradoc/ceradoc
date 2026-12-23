# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # A bibliography reference need: target anchor id plus optional
    # clause locator (`<<ISO7301,clause=3.1>>` => id "ISO7301",
    # clause "3.1").
    class BibNeed < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :clause, :string

      key_value do
        map 'id', to: :id
        map 'clause', to: :clause
      end
    end
  end
end
