# frozen_string_literal: true

module Ceradoc
  module Reference
    module Materializer
      # Registry of materializers keyed by [kind, presentation, format].
      # Lookup falls back on +:any+ — so a materializer registered for
      # +[:link, :any, :html]+ handles every presentation in HTML.
      # Most specific key wins (concrete > :any).
      #
      # Format gems register their materializers process-wide via
      # +.register_global+ (OCP): every registry instance picks them up
      # on first use, and dispatch code never changes.
      class Registry
        # Core ships only the node-preserving fallback. Format-specific
        # materializers live in the format gems (ceradoc-html,
        # ceradoc-adoc, ...) and register globally at load time. Those
        # load-time registrations are published as a frozen read-only
        # snapshot; runtime registrations are per-Ractor state layered
        # over it.
        BUILTINS = [Materializer::Passthrough].freeze
        GLOBAL_BUILTINS = [] # rubocop:disable Style/MutableConstant -- frozen after format load

        class << self
          def register_global(klass)
            if RactorSupport.main_ractor? && !GLOBAL_BUILTINS.frozen?
              GLOBAL_BUILTINS << klass unless GLOBAL_BUILTINS.include?(klass)
            else
              overlay = runtime_registrations
              overlay << klass unless overlay.include?(klass)
            end
          end

          def global_registrations
            (GLOBAL_BUILTINS + runtime_registrations).uniq
          end

          def reset_globals!
            GLOBAL_BUILTINS.clear unless GLOBAL_BUILTINS.frozen?
            runtime_registrations.clear
          end

          def seal!
            GLOBAL_BUILTINS.freeze unless GLOBAL_BUILTINS.frozen?
          end

          private

          def runtime_registrations
            RactorSupport.fetch(:reference_materializer_globals) { [] }
          end
        end

        def initialize
          @by_key = {}
          @builtins_registered = false
        end

        def register(klass)
          ensure_builtins_registered!
          @by_key[EntryKey.new(klass.kind, klass.presentation, klass.format)] = klass
        end

        def lookup(kind:, presentation:, format:)
          ensure_builtins_registered!
          find_most_specific(kind, presentation, format) ||
            find_most_specific(kind, presentation, :any) ||
            find_most_specific(kind, :any, format) ||
            find_most_specific(kind, :any, :any) ||
            find_most_specific(:any, :any, :any)
        end

        def registered
          ensure_builtins_registered!
          @by_key.dup
        end

        def reset!
          @by_key.clear
          @builtins_registered = false
        end

        private

        def find_most_specific(kind, presentation, format)
          @by_key[EntryKey.new(kind.to_sym, presentation.to_sym, format.to_sym)]
        end

        def ensure_builtins_registered!
          return if @builtins_registered

          register_builtins!
          @builtins_registered = true
        end

        def register_builtins!
          (BUILTINS + self.class.global_registrations).each do |k|
            @by_key[EntryKey.new(k.kind, k.presentation, k.format)] = k
          end
        end

        # Internal composite key for the registry. Equality based on
        # the three symbol values so two equivalent tuples compare equal.
        class EntryKey
          attr_reader :kind, :presentation, :format

          def initialize(kind, presentation, format)
            @kind = kind.to_sym
            @presentation = presentation.to_sym
            @format = format.to_sym
          end

          def ==(other)
            other.is_a?(EntryKey) &&
              kind == other.kind &&
              presentation == other.presentation &&
              format == other.format
          end
          alias eql? ==

          def hash
            [kind, presentation, format].hash
          end
        end
        private_constant :EntryKey
      end
    end
  end
end
