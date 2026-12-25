# frozen_string_literal: true

module Ceradoc
  module Reference
    class Edge < Lutaml::Model::Serializable
      # Registry mapping kind symbol → Entry(name, options_class).
      # Built-in kinds are registered lazily on first access. External
      # gems add kinds via +Edge.register_kind+ (OCP).
      #
      # +register+ always forces builtin registration first, so an
      # external registration made before first use is never clobbered
      # by the lazy builtin pass.
      module Kind
        Entry = Struct.new(:name, :options_class)
        private_constant :Entry

        BUILTIN_DEFINITIONS = [
          %i[navigation NavigationOptions],
          %i[citation CitationOptions],
          %i[link LinkOptions],
          %i[include IncludeOptions],
          %i[embed IncludeOptions],
          %i[image_ref ImageRefOptions],
          %i[footnote_ref FootnoteRefOptions]
        ].map(&:freeze).freeze
        private_constant :BUILTIN_DEFINITIONS

        class << self
          def register(name, options_class: nil)
            runtime_entries[name.to_sym] = Entry.new(name.to_sym, options_class)
          end

          def names
            (builtin_entries.keys + runtime_entries.keys).uniq
          end

          def options_class_for(name)
            entry = entry_for(name)
            entry&.options_class
          end

          def entry_for(name)
            runtime_entries[name.to_sym] || builtin_entries[name.to_sym]
          end

          def reset!
            runtime_entries.clear
          end

          def ensure_builtins_registered!
            builtin_entries
            nil
          end

          private

          def builtin_entries
            RactorSupport.fetch(:reference_edge_kind_builtins) do
              BUILTIN_DEFINITIONS.each_with_object({}) do |(name, const_name), entries|
                entries[name] = Entry.new(name, Edge.const_get(const_name))
              end.freeze
            end
          end

          def runtime_entries
            RactorSupport.fetch(:reference_edge_kinds) { {} }
          end
        end
      end
    end
  end
end
