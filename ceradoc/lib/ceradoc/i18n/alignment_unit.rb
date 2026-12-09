# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module I18n
    # One translatable unit of an aligned pair (i18n M2, #393): a
    # section of the base tree paired with its translated counterpart.
    # Pure data — the lutaml declarations generate every (de)serialization.
    class AlignmentUnit < Lutaml::Model::Serializable
      STATUSES = %w[untranslated mt human-approved].freeze

      attribute :key, :string
      attribute :source_digest, :string
      attribute :translated_digest, :string
      attribute :status, :string, default: -> { 'untranslated' }
      attribute :provenance, AlignmentProvenance

      def validate!
        unless STATUSES.include?(status)
          raise ArgumentError,
                "unit status must be one of #{STATUSES.join(', ')} (got #{status.inspect})"
        end

        self
      end
    end
  end
end
