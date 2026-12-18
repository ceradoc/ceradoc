# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module AsciiDoc
    module Transform
      # The declared correspondence tables (SSOT stage 3, ceradoc#387):
      # ToCoreModel/FromCoreModel registration reads class->hook pairs
      # from grammar/ceradoc-adoc.correspondences.yml instead of
      # hand-coded registrations. The hooks themselves stay on the
      # element transformer modules — the table only declares which
      # module owns each pair, its dispatch priority, and its static
      # arguments. `ignore` marks parse-only bookkeeping nodes that
      # carry no renderable text and map to nothing at the CoreModel
      # boundary.
      module Correspondence
        TABLE_PATH = File.expand_path('../../../../grammar/ceradoc-adoc.correspondences.yml', __dir__)

        TO_CORE_MODULES = {
          'document' => ElementTransformers::DocumentTransformer,
          'block' => ElementTransformers::BlockTransformer,
          'list' => ElementTransformers::ListTransformer,
          'inline' => ElementTransformers::InlineTransformer,
          'table' => ElementTransformers::TableTransformer,
          'other' => ElementTransformers::OtherTransformer,
          'include' => ElementTransformers::IncludeTransformer
        }.freeze
        FROM_CORE_MODULES = { 'core' => FromCoreModel }.freeze

        IGNORE = ->(_model) {}

        class << self
          def register_to_core!(registry = Registry)
            register_direction!(table.fetch('to_core_model'), Ceradoc::AsciiDoc::Model,
                                TO_CORE_MODULES, registry)
          end

          def register_from_core!(registry = Registry)
            register_direction!(table.fetch('from_core_model'), Ceradoc::CoreModel,
                                FROM_CORE_MODULES, registry)
          end

          def table
            @table ||= YAML.safe_load_file(TABLE_PATH)
          end

          private

          def register_direction!(entries, namespace, modules, registry)
            entries.each do |short_name, entry|
              klass = namespace.const_get(short_name)
              callable = callable_for(entry, modules)

              if entry['priority']
                registry.register_with_priority(klass, callable, priority: entry['priority'])
              else
                registry.register(klass, callable)
              end
            end
          end

          def callable_for(entry, modules)
            return IGNORE if entry['hook'] == 'ignore'

            target = modules.fetch(entry.fetch('transformer'))
            hook = entry.fetch('hook').to_sym
            args = Array(entry['args'])

            ->(model) { target.public_send(hook, model, *args) }
          end
        end
      end
    end
  end
end
