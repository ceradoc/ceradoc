# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      autoload :TransformerRegistry, "#{__dir__}/transform/transformer_registry"
      autoload :Registry, "#{__dir__}/transform/transformer_registry"
      autoload :Correspondence, "#{__dir__}/transform/correspondence"
      autoload :ToCoreModel, "#{__dir__}/transform/to_core_model"
      autoload :ToCoreModelRegistrations, "#{__dir__}/transform/to_core_model_registrations"
      autoload :FromCoreModel, "#{__dir__}/transform/from_core_model"
      autoload :ListBuilding, "#{__dir__}/transform/from_core_model/list_building"
      autoload :ReviewerBuilding, "#{__dir__}/transform/from_core_model/reviewer_building"
      autoload :VerbatimBuilding, "#{__dir__}/transform/from_core_model/verbatim_building"
      autoload :InlineBuilding, "#{__dir__}/transform/from_core_model/inline_building"
      autoload :FromCoreModelRegistrations, "#{__dir__}/transform/from_core_model_registrations"
      autoload :TextExtractVisitor, "#{__dir__}/transform/text_extract_visitor"
      autoload :InlineTransformVisitor, "#{__dir__}/transform/inline_transform_visitor"
      autoload :ElementTransformers, "#{__dir__}/transform/element_transformers"
      autoload :FrontmatterAttributeMap, "#{__dir__}/transform/frontmatter_attribute_map"
      autoload :CalloutMerger, "#{__dir__}/transform/callout_merger"
      autoload :AttributeListToMetadata, "#{__dir__}/transform/attribute_list_to_metadata"
      autoload :DocumentAttributeEntries, "#{__dir__}/transform/document_attribute_entries"
    end
  end
end
