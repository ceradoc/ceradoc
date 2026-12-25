# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Latex
    module Transform
      # The declared correspondence table (the #384/#387 pattern): the
      # Latex::Model <-> CoreModel dispatch reads class->hook pairs from
      # grammar/ceradoc-latex.correspondences.yml instead of a hand-coded
      # case/when. Lookup walks the class ancestors, so a subclass entry wins
      # over its parent's.
      module Correspondence
        TABLE_PATH = File.expand_path('../../../../grammar/ceradoc-latex.correspondences.yml',
                                      __dir__).freeze

        class << self
          # @return [Symbol, nil] the FromCoreModel hook for the class or any
          #   ancestor, or nil when nothing covers it
          def from_core(klass)
            lookup(klass, 'from_core_model')
          end

          # @return [Symbol, nil] the ToCoreModel hook for the class or any
          #   ancestor, or nil when nothing covers it
          def to_core(klass)
            lookup(klass, 'to_core_model')
          end

          def table
            RactorSupport.fetch(:latex_correspondence_table) do
              YAML.safe_load_file(TABLE_PATH).freeze
            end
          end

          private

          def lookup(klass, direction)
            entries = table[direction] || {}
            klass.ancestors.each do |ancestor|
              entry = entries[short_name(ancestor)]
              return entry['hook'].to_sym if entry
            end
            nil
          end

          def short_name(klass)
            klass.name.to_s.delete_prefix('Ceradoc::CoreModel::')
                 .delete_prefix('Ceradoc::Latex::Model::')
          end
        end
      end
    end
  end
end
