# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # What a CoreModel node anchors.
    class Provides < Lutaml::Model::Serializable
      attribute :clause, ProvidesClause, collection: true

      key_value do
        map 'clause', to: :clause
      end

      def empty?
        Array(clause).empty?
      end
    end
  end
end
