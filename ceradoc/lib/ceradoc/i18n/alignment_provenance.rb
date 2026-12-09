# frozen_string_literal: true

module Ceradoc
  module I18n
    # Per-unit provenance (i18n M2, #393): which engine produced the
    # translation, when, and against which source digest.
    class AlignmentProvenance < Lutaml::Model::Serializable
      attribute :engine, :string
      attribute :date, :string
      attribute :source_digest, :string
    end
  end
end
