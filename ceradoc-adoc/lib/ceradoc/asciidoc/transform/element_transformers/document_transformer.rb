# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      module ElementTransformers
        class DocumentTransformer
          class << self
            def transform_document(doc)
              title_text = ToCoreModel.extract_title_text(doc.header&.title)
              # Recover attribute entries the paragraph rule soft-wrapped
              # into body paragraphs (#376 kotoshu fixture) before the
              # document attribute snapshot below is taken.
              DocumentAttributeEntries.hoist!(doc)
              attributes = ToCoreModel.extract_document_attributes(doc)
              children = ToCoreModel.transform(doc.sections || doc.contents || [])
              children = CalloutMerger.call(children)
              children = prepend_frontmatter(children, doc.frontmatter)
              children = insert_title_heading_after_frontmatter(children, title_text, doc.id)
              children = resolve_attribute_references(children, attributes)

              Ceradoc::CoreModel::DocumentElement.new(
                id: doc.id,
                title: title_text,
                attributes: attributes,
                children: children
              )
            end

            # If the AsciiDoc document carried raw frontmatter text, parse
            # it via Codec into a typed FrontmatterBlock and prepend it so
            # it participates in the standard block pipeline. Codec is the
            # single source of truth for YAML parsing (DRY/MECE).
            def prepend_frontmatter(children, frontmatter_text)
              return children if frontmatter_text.nil? || frontmatter_text.strip.empty?

              block = Ceradoc::CoreModel::FrontmatterBlock::Codec.from_yaml(frontmatter_text)
              [block, *children]
            end

            # Per the AsciiDoc spec, the document title (`= Title`) is the
            # document's level-0 heading. Asciidoctor renders it as an
            # <h1> at the top of the body by default. Emit a HeaderElement
            # at level 0 as the first body child (after any FrontmatterBlock)
            # so consumers that walk the body's children see the title —
            # the standard ProseMirror/HTML rendering pattern — instead of
            # having to read DocumentElement.title separately.
            #
            # The title attribute on DocumentElement is preserved for
            # consumers that read it directly. The FromCoreModel Document
            # transformer consumes the HeaderElement when constructing
            # Model::Header so AsciiDoc round-trip does not double-render.
            def insert_title_heading_after_frontmatter(children, title_text, doc_id)
              return children if title_text.nil? || title_text.strip.empty?
              return children if children.any? { |c| title_heading?(c) }

              title_id = doc_id || Ceradoc::CoreModel::IdGenerator
                         .generate_from_title(title_text)
              title_heading = Ceradoc::CoreModel::HeaderElement.new(
                level: 0,
                title: title_text,
                content: title_text,
                id: title_id
              )
              frontmatter_count = children.count do |child|
                child.is_a?(Ceradoc::CoreModel::FrontmatterBlock)
              end
              children.insert(frontmatter_count, title_heading)
            end

            def title_heading?(child)
              child.is_a?(Ceradoc::CoreModel::HeaderElement) &&
                child.level.to_i.zero?
            end

            # Resolve `{name}` attribute references in the body against the
            # document's own declared attributes. Single source of truth:
            # the resolver lives in core so other format gems can reuse it
            # when they have equivalent reference macros.
            def resolve_attribute_references(children, attributes)
              return children if attributes.nil? || attributes.keys.empty?

              Ceradoc::CoreModel::AttributeReferenceResolver.call(children, attributes)
            end

            def transform_section(section, parent_id: nil)
              title_text = ToCoreModel.extract_title_text(section.title)
              section_id = section.id || Ceradoc::CoreModel::IdGenerator.generate_from_title(
                title_text, parent_id: parent_id
              )

              content_children = ToCoreModel.transform(section.contents || [])
              content_children = CalloutMerger.call(content_children)
              nested_sections = (section.sections || []).map do |child|
                transform_section(child, parent_id: section_id)
              end

              Ceradoc::CoreModel::SectionElement.new(
                id: section_id,
                level: section.level,
                title: title_text,
                children: content_children + nested_sections,
                attributes: section_metadata_from(section),
                lang: Ceradoc::AsciiDoc::Transform::AttributeListToMetadata.lang_from(section.attribute_list),
                source_line: section.source_line
              )
            end

            # Delegates to Transform::AttributeListToMetadata for the typed
            # Model::AttributeList -> CoreModel::Metadata conversion. The
            # helper handles the nil/non-AttributeList guard and is the
            # single source of truth shared with Builder::ElementBuilder.
            def section_metadata_from(section)
              Ceradoc::AsciiDoc::Transform::AttributeListToMetadata
                .call(section.attribute_list)
            end
          end
        end
      end
    end
  end
end
