# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module I18n
    # The anchor-first map of alignment units (i18n M2, #393). Units
    # are keyed anchor-first, then heading digest, then order — the
    # same resolution a transplant uses to find where a translated
    # unit belongs.
    class AlignmentMap < Lutaml::Model::Serializable
      attribute :source_lang, :string
      attribute :target_lang, :string
      attribute :units, AlignmentUnit, collection: true

      # @return [AlignmentUnit, nil] the unit for a base-tree section:
      #   anchor (section id) first, then heading digest, then ordinal
      def unit_for(anchor:, heading_digest:, order:)
        by_key(anchor) || by_key(heading_digest) || units[order]
      end

      def by_key(key)
        units.find { |unit| unit.key == key }
      end
    end
  end
end
