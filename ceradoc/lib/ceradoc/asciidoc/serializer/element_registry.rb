# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Serializer
      # Registry for mapping Ceradoc model classes to their AsciiDoc serializers.
      #
      # Built-in serializer classes are published as frozen global read-only
      # content from the main Ractor so every worker can resolve them without
      # loading serializer files or reading main-Ractor mutable state. Runtime
      # registrations, overrides, unregistrations, and clears are per-Ractor
      # state layered over that snapshot.
      #
      # @example Registering a custom serializer
      #   ElementRegistry.override(Model::Paragraph, CustomParagraphSerializer)
      #
      # @example Wrapping an existing serializer
      #   original = ElementRegistry.get(Model::Paragraph)
      #   ElementRegistry.override(Model::Paragraph, WrapperSerializer.new(original))
      class ElementRegistry
        BUILTIN = {} # rubocop:disable Style/MutableConstant -- frozen after built-in load
        TOMBSTONE = Object.new.freeze
        STATE_KEY = :asciidoc_serializer_registry
        private_constant :BUILTIN, :TOMBSTONE, :STATE_KEY

        class << self
          def register(model_class, serializer_class)
            if RactorSupport.main_ractor? && !BUILTIN.frozen?
              BUILTIN[model_class] = serializer_class
            else
              state[:entries][model_class] = serializer_class
            end
            serializer_class
          end

          def override(model_class, serializer_class)
            previous = get(model_class)
            register(model_class, serializer_class)
            previous
          end

          def unregister(model_class)
            previous = get(model_class)
            if RactorSupport.main_ractor? && !BUILTIN.frozen?
              BUILTIN.delete(model_class)
            elsif state[:cleared]
              state[:entries].delete(model_class)
            elsif BUILTIN.key?(model_class)
              state[:entries][model_class] = TOMBSTONE
            else
              state[:entries].delete(model_class)
            end
            previous
          end

          def get(model_class)
            entries = state[:entries]
            if entries.key?(model_class)
              value = entries[model_class]
              value.equal?(TOMBSTONE) ? nil : value
            elsif state[:cleared]
              nil
            else
              BUILTIN[model_class]
            end
          end

          def lookup(model_class)
            serializer_class = get(model_class)
            return serializer_class if serializer_class

            raise ArgumentError,
                  "No serializer registered for #{model_class.name}. " \
                  'Please register a serializer in ElementRegistry, or the serializer ' \
                  'may not have been loaded yet (check Registrations.load_all!)'
          end

          def registered_models
            entries = state[:entries]
            keys = if state[:cleared]
                     []
                   else
                     BUILTIN.keys.reject { |key| entries[key].equal?(TOMBSTONE) }
                   end
            keys + entries.reject { |_, value| value.equal?(TOMBSTONE) }.keys
          end

          def registered?(model_class)
            !get(model_class).nil?
          end

          def clear!
            if RactorSupport.main_ractor? && !BUILTIN.frozen?
              BUILTIN.clear
            else
              state[:entries].clear
              state[:cleared] = true
            end
          end

          # Freeze the main Ractor's built-in serializer map so workers can
          # read it as shareable global content.
          def seal!
            BUILTIN.freeze unless BUILTIN.frozen?
          end

          private

          def state
            RactorSupport.fetch(STATE_KEY) do
              { entries: {}, cleared: false }
            end
          end
        end
      end
    end
  end
end
