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
      attribute :extra_params, AnnotationParam, collection: true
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
      attribute :line, :integer
      attribute :column, :integer
    end

    # A CHAM zero-width marker range retained in the CoreModel parsing
    # bridge so CoreModel -> CHAM preserves marker offsets and lengths.
    class AnnotationMarker < Base
      attribute :id, :integer
      attribute :section_index, :integer
      attribute :block_index, :integer
      attribute :block_index_in_section, :integer
      attribute :offset, :integer
      attribute :length, :integer
      attribute :text, :string
      attribute :line, :integer
      attribute :column, :integer
    end

    # A CHAM structural text-section boundary retained in the CoreModel
    # parsing bridge for round-trip.
    class AnnotationTextSection < Base
      attribute :level, :string
      attribute :label, :string
      attribute :index, :integer
      attribute :start_block, :integer
      attribute :end_block, :integer
    end
  end
end
