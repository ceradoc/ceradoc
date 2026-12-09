# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module I18n
    # The aligned-tree declaration (i18n M1b, #392): a directory whose
    # children are per-language mirror trees (en/, jp/, ...) of one
    # document. `mode` distinguishes the representation: `inline`
    # carries `[lang=...]`-tagged sections in one tree (M1a);
    # `aligned` declares the mirror-directory convention this module
    # validates.
    class AlignedConfig < Lutaml::Model::Serializable
      MODES = %w[inline aligned].freeze

      attribute :mode, :string, default: -> { 'aligned' }
      attribute :languages, :string, collection: true

      def aligned?
        mode == 'aligned'
      end

      def validate!
        unless MODES.include?(mode)
          raise ArgumentError,
                "i18n mode must be one of #{MODES.join(', ')} (got #{mode.inspect})"
        end
        raise ArgumentError, 'aligned mode requires at least two languages' if aligned? && Array(languages).size < 2

        self
      end
    end
  end
end
