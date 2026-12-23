# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      # Creates drops for CoreModel objects. The model → drop binding is
      # derived from each drop class's {Base.for_model} declaration —
      # read-only class data shared by every Ractor — and the derived
      # table is cached per Ractor. Nothing is registered at load time.
      module DropFactory
        # Drop autoloads in dependency order (bases before subclasses).
        EAGER_LOAD_ORDER = %i[Base AnnotationDrop BlockDrop ListBlockDrop ListItemDrop
                              TableDrop TableRowDrop TableCellDrop ImageDrop InlineElementDrop RawInlineElementDrop
                              BibliographyEntryDrop BibliographyDrop TocEntryDrop TocDrop DefinitionItemDrop
                              DefinitionListDrop TermDrop FootnoteDrop TextContentDrop DocumentDrop].freeze
        private_constant :EAGER_LOAD_ORDER

        class << self
          def create(obj)
            return nil if obj.nil?
            return obj.map { |o| create(o) } if obj.is_a?(Array)
            return Escape.escape_html(obj) if obj.is_a?(String)
            return obj.to_s if obj.is_a?(Numeric) || obj.is_a?(TrueClass) || obj.is_a?(FalseClass)

            pair = lookup_pair(obj)
            return pair.last.new(obj) if pair

            Escape.escape_html(obj.to_s)
          end

          def drop_class_for(model)
            lookup_pair(model)&.last
          end

          def template_type_for(model)
            drop_class_for(model)&.new(model)&.template_type
          end

          private

          # [model class, drop class] pairs, most specific model first.
          def registry
            RactorSupport.fetch(:html_drop_registry) do
              pairs = EAGER_LOAD_ORDER.flat_map do |sym|
                drop_class = Drop.const_get(sym)
                drop_class.model_classes.map { |model_class| [model_class, drop_class] }
              end
              pairs.sort_by { |klass, _| -klass.ancestors.length }
            end
          end

          def lookup_pair(obj)
            registry.find { |klass, _drop_class| obj.is_a?(klass) }
          end
        end
      end
    end
  end
end
