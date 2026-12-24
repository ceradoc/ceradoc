# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Oscal
    module Transform
      # Declared correspondence table (SSOT stage 3, ceradoc#387):
      # CoreModel class short name -> OSCAL projection hook. Lookup walks
      # the class ancestors, so a subclass entry wins over its parent's.
      module Correspondence
        TABLE_PATH = File.expand_path('../../../../grammar/ceradoc-oscal.correspondences.yml', __dir__).freeze

        class << self
          def from_core(klass)
            lookup(klass, 'from_core_model')
          end

          def table
            RactorSupport.fetch(:oscal_correspondence_table) do
              YAML.safe_load_file(TABLE_PATH)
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
          end
        end
      end
    end
  end
end
