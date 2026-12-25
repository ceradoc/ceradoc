# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      autoload :TextExtractVisitor, "#{__dir__}/transform/text_extract_visitor"
      autoload :AttributeListToMetadata, "#{__dir__}/transform/attribute_list_to_metadata"
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
      autoload :EngineDegradation, "#{__dir__}/transform/engine_degradation"
      autoload :TableCellEscaping, "#{__dir__}/transform/table_cell_escaping"

      module ElementTransformers
        autoload :AdmonitionStyles, "#{__dir__}/transform/element_transformers/admonition_styles"
      end
    end
  end
end
