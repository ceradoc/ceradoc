# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # Typed CHAM annotation parameter, retained in the CoreModel parsing
    # bridge without turning annotations into hash bags.
    class AnnotationParam < Base
      attribute :key, :string
      attribute :value, :string
    end

    # A CHAM annotation range attached to a CoreModel document. This is a
    # typed parsing-model layer; Metanorma semantic annotation policy is
    # handled downstream.
    class AnnotationSpan < Base
      attribute :section_name, :string
      attribute :target, :string
      attribute :kind, :string
      attribute :marker_id, :integer
      attribute :params, AnnotationParam, collection: true
      attribute :headword, :string
      attribute :value, :string
      attribute :contributor, :string
      attribute :role, :string
      attribute :dynasty, :string
      attribute :era, :string
      attribute :era_code, :string
      attribute :era_year, :integer
      attribute :iso, :integer
      attribute :nature, :string
    end
  end
end
