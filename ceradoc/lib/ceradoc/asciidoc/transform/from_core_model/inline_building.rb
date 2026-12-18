# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Span construction for the AsciiDoc view: `[role]#text#` styled
      # spans carry their attribute list on the CoreModel element's
      # generic attribute bag — positional entries under the reserved
      # name `positional`, named entries under their own names.
      module InlineBuilding
        def span_model(inline, unconstrained:)
          Ceradoc::AsciiDoc::Model::Inline::Span.new(
            text: inline.content.to_s,
            attributes: span_attribute_list(inline),
            unconstrained: unconstrained
          )
        end

        # Rebuild the adoc AttributeList from the CoreModel element's
        # generic attribute bag: `positional` entries first (in order),
        # then named attributes grouped per name (one ElementAttribute
        # per value).
        def span_attribute_list(inline)
          entries = Array(inline.element_attributes)
          return nil if entries.empty?

          list = Ceradoc::AsciiDoc::Model::AttributeList.new
          named = []
          entries.each do |attribute|
            if attribute.name == ElementTransformers::InlineTransformer::POSITIONAL_ATTRIBUTE
              list.add_positional(attribute.value.to_s)
            else
              named << attribute
            end
          end
          groups = named.each_with_object([]) do |attribute, acc|
            if acc.last && acc.last.first == attribute.name
              acc.last.last << attribute.value.to_s
            else
              acc << [attribute.name, [attribute.value.to_s]]
            end
          end
          groups.each { |name, values| list.add_named(name, values) }
          list
        end
      end
    end
  end
end
