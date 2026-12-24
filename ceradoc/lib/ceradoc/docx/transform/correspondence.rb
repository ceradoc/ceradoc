# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Docx
    module Transform
      # The declared correspondence table (SSOT stage 3, ceradoc#387):
      # the docx forward dispatch reads class->hook pairs from
      # grammar/ceradoc-docx.correspondences.yml instead of a hand-coded
      # case/when. Lookup walks the class ancestors, so a subclass entry
      # wins over its parent's — the same precedence the case/when
      # encoded with its arm order.
      module Correspondence
        TABLE_PATH = File.expand_path('../../../../grammar/ceradoc-docx.correspondences.yml', __dir__).freeze

        class << self
          # @return [Symbol, nil] the FromCoreModel hook for the class or
          #   any ancestor, or nil when nothing covers it (caller falls
          #   back to identity)
          def from_core(klass)
            lookup(klass, 'from_core_model')
          end

          def table
            RactorSupport.fetch(:docx_correspondence_table) do
              YAML.safe_load_file(TABLE_PATH)
            end
          end

          private

          def lookup(klass, direction)
            klass.ancestors.each do |ancestor|
              entry = table[direction][short_name(ancestor)]
              return entry['hook'].to_sym if entry
            end
            nil
          end

          def short_name(klass)
            name = klass.name.to_s
            name.delete_prefix('Ceradoc::CoreModel::')
          end
        end
      end
    end
  end
end
