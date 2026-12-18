# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Markdown
    module Transform
      # The declared correspondence tables (SSOT stage 3, ceradoc#387):
      # the ToCoreModel/FromCoreModel dispatch reads class->hook pairs
      # from grammar/ceradoc-markdown.correspondences.yml instead of a
      # hand-coded case/when. Lookup walks the class ancestors, so a
      # subclass entry wins over its parent's — the same precedence the
      # case/when encoded with its arm order.
      module Correspondence
        TABLE_PATH = File.expand_path('../../../../grammar/ceradoc-markdown.correspondences.yml', __dir__)

        class << self
          # @return [Array(Symbol, Array), nil] the hook name and its
          #   declared extra arguments, or nil when no entry covers the
          #   class or any ancestor
          def to_core(klass)
            lookup(klass, :to_core_model)
          end

          def from_core(klass)
            lookup(klass, :from_core_model)
          end

          def table
            @table ||= YAML.safe_load_file(TABLE_PATH)
          end

          private

          def lookup(klass, direction)
            klass.ancestors.each do |ancestor|
              entry = table[direction.to_s][short_name(ancestor)]
              next unless entry

              return [entry['hook'].to_sym, Array(entry['args'])]
            end
            nil
          end

          def short_name(klass)
            name = klass.name.to_s
            name.delete_prefix('Ceradoc::Markdown::').delete_prefix('Ceradoc::CoreModel::')
          end
        end
      end
    end
  end
end
