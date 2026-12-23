# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # What a CoreModel node references: anchor targets and bibliography
    # citations (with clause locators).
    class Needs < Lutaml::Model::Serializable
      attribute :anchors, :string, collection: true
      attribute :bib, BibNeed, collection: true

      key_value do
        map 'anchors', to: :anchors
        map 'bib', to: :bib
      end

      def empty?
        Array(anchors).empty? && Array(bib).empty?
      end
    end
  end
end
