# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Transform
      # Selagraph format model -> CoreModel.
      #
      # Typed end to end: every Selagraph node maps to a CoreModel class, and
      # the namespaced semantic `type:` a section declares is carried as data
      # on a typed {CoreModel::ElementAttribute} — never sniffed out of prose
      # and never compared as a string later.
      #
      # Constructs with no CoreModel equivalent (a method call, an assignment)
      # become {CoreModel::PassBlock} whose content is the Selagraph source
      # spelling, which is what "pass this through" means; {FromCoreModel}
      # re-reads it through the parser, so nothing is lost and no
      # format-specific discriminator is invented.
      class ToCoreModel
        # The dotted key prefix a metadata block's entries flatten into.
        # `{ iso-standard.meta.identifier.docnumber }` is a reference into
        # exactly this key space, so flattening to the syntax's own dotted
        # paths keeps the interpolation resolvable.
        META_SUFFIX = '.meta'

        class << self
          def transform(document)
            new.transform(document)
          end
        end

        def transform(document)
          raise ArgumentError, "Expected a Selagraph::Model::Document, got #{document.class}" unless
            document.is_a?(Model::Document)

          root = CoreModel::DocumentElement.new(children: [])
          blocks = body_blocks(Array(document.blocks))
          apply_document_frame(root, document, blocks)
          root.children = convert_all(blocks.reject { |node| frame_node?(node) })
          root.title = document_title(document)
          root
        end

        private

        # ---- document frame ----

        def apply_document_frame(root, document, blocks)
          metadata = CoreModel::Metadata.new
          element_attributes = []

          # The interpreter line lives on the document, not in its block list.
          metadata['selagraph.shebang'] = document.shebang.text if document.shebang

          Array(blocks).each do |node|
            case node
            when Model::Shebang
              metadata['selagraph.shebang'] = node.text
            when Model::Preamble
              metadata['selagraph.preamble'] = node.directive
            when Model::ModuleImport
              element_attributes << CoreModel::ElementAttribute.new(name: 'use', value: node.name)
            when Model::MetadataBlock
              flatten_entries(node.entries, [node.namespace, 'meta'].compact.join('.'), metadata)
            when Model::ModuleConfig
              flatten_attributes(node.entries, node.module_name, element_attributes)
            when Model::DocumentAttribute
              metadata[node.key] = node.value
            when Model::ModeDirective
              metadata['selagraph.mode'] = node.mode
            end
          end

          root.attributes = metadata unless metadata.entries.to_a.empty?
          root.element_attributes = element_attributes unless element_attributes.empty?
        end

        # Metadata blocks flatten into the syntax's own dotted key space, so
        # `{ iso-standard.meta.identifier.docnumber }` is a reference into
        # exactly these keys.
        # The document frame — everything that describes the document rather
        # than sitting in its body — is folded into CoreModel metadata and
        # element attributes, and is therefore not converted again as a block.
        def frame_node?(node)
          case node
          when Model::Shebang, Model::Preamble, Model::ModuleImport, Model::MetadataBlock,
               Model::ModuleConfig, Model::DocumentAttribute, Model::ModeDirective
            true
          else
            false
          end
        end

        # `= Title` is the document title, not a body section: it becomes the
        # document element's own title so no format duplicates it.
        def title_node?(node)
          node.is_a?(Model::Section) && node.level.to_i.zero?
        end

        # The parser nests the whole document under `= Title` (that is what a
        # document title means in Selagraph), so the title section's own
        # blocks ARE the body. They are lifted to the top level here: dropping
        # the title section outright would drop everything under it (#626).
        def body_blocks(blocks)
          title = title_section_in(blocks)
          blocks.flat_map { |node| node.equal?(title) ? Array(node.blocks) : [node] }
        end

        def title_section_in(blocks)
          blocks.find { |node| title_node?(node) }
        end

        def flatten_entries(entries, prefix, metadata)
          Array(entries).each do |entry|
            path = [prefix, entry.key].compact.join('.')
            metadata[path] = entry.value unless entry.value.nil?
            flatten_entries(entry.entries, path, metadata)
          end
        end

        # Module configuration is a different channel from metadata: it
        # configures the vocabulary rather than describing the document, so
        # it rides on typed element attributes under a `config.` prefix and
        # the two never collide on the way back.
        def flatten_attributes(entries, prefix, attributes)
          Array(entries).each do |entry|
            path = [prefix, entry.key].compact.join('.')
            unless entry.value.nil?
              attributes << CoreModel::ElementAttribute.new(name: "config.#{path}",
                                                            value: entry.value)
            end
            flatten_attributes(entry.entries, path, attributes)
          end
        end

        def document_title(document)
          title_section_in(Array(document.blocks))&.title
        end

        # ---- blocks ----

        def convert_all(nodes)
          Array(nodes).flat_map do |node|
            convert_node(node).map { |converted| attach_declarations(converted, node) }
          end
        end

        # A block's declaration list and a typed block's field lines travel
        # as typed element attributes of the converted node, whatever its
        # CoreModel class — the canonical model records the meaning and not
        # the spelling. A section's declarations are already carried by its
        # attribute block, and a term's by its own field mapping.
        def attach_declarations(converted, node)
          return converted unless converted.is_a?(CoreModel::Base)
          return converted if node.is_a?(Model::Section)

          declarations = declaration_attributes(node)
          fields = node.is_a?(Model::Term) ? [] : field_attributes(node)
          block_attributes = block_attribute_attributes(node)
          return converted if declarations.empty? && fields.empty? && block_attributes.empty?

          converted.element_attributes = Array(converted.element_attributes) +
                                         declarations + fields + block_attributes
          converted
        end

        def declaration_attributes(node)
          return [] unless node.attribute_exist?(:declarations)

          Array(node.declarations).map do |declaration|
            CoreModel::ElementAttribute.new(name: declaration.key, value: declaration.value)
          end
        end

        def field_attributes(node)
          return [] unless node.attribute_exist?(:fields)

          Array(node.fields).map do |field|
            CoreModel::ElementAttribute.new(name: field.name, value: field.value)
          end
        end

        # A block attribute line that is not a declaration list — `[cols=…]`,
        # `[%inline-header]`, `[appendix,obligation=normative]` — is carried
        # verbatim, because it is spelling the CoreModel has no typed slot
        # for; the way back restores the `[...]` line from it.
        def block_attribute_attributes(node)
          return [] unless node.attribute_exist?(:block_attributes)

          Array(node.block_attributes).reject { |text| DeclarationList.declaration?(text) }
                                      .map do |text|
            CoreModel::ElementAttribute.new(name: BLOCK_ATTRIBUTE_KEY, value: text)
          end
        end

        def convert_node(node)
          case node
          when Model::Section then [convert_section(node)]
          when Model::Paragraph then convert_paragraph_node(node)
          when Model::Term then [convert_term(node)]
          when Model::ReviewAnnotation then [convert_review(node)]
          when Model::Admonition then [convert_admonition(node)]
          when Model::CommentLine
            [CoreModel::CommentLine.new(text: node.text, id: anchor_of(node))]
          when Model::CommentBlock
            [CoreModel::CommentBlock.new(content: node.text, id: anchor_of(node))]
          when Model::Image
            [CoreModel::Image.new(src: node.target, alt: node.alt, caption: node.title, id: anchor_of(node))]
          when Model::Table then [convert_table(node)]
          when Model::List then [convert_list(node)]
          when Model::Bibliography then [convert_bibliography(node)]
          when Model::Definition then [convert_definition(node)]
          when Model::DelimitedBlock then convert_delimited(node)
          when Model::Insertion
            # An insertion pulls in a module-declared element, not a file, so
            # it is passed through with its spelling rather than registered as
            # a file include the resolver would try to open.
            [CoreModel::PassBlock.new(content: "<#{node.target}>\n", id: anchor_of(node))]
          when Model::MethodCall, Model::Assignment, Model::Attribute,
               Model::ModuleImport, Model::MetadataBlock, Model::ModuleConfig,
               Model::DocumentAttribute, Model::Preamble, Model::Shebang
            [CoreModel::PassBlock.new(content: Serializer.new.serialize(node), id: anchor_of(node))]
          when Model::ModuleDeclaration then [convert_module_declaration(node)]
          when Model::RuleDeclaration then [convert_rule_declaration(node)]
          when Model::AssertStatement then [convert_assert_statement(node)]
          else
            []
          end
        end

        # ---- interpretive declarations ----

        # An interpretive declaration (`module`, `rule`, `assert`) has no
        # CoreModel counterpart; it passes through with its Selagraph source
        # spelling, exactly like a method call, and {FromCoreModel} re-reads
        # it through the parser so the node returns with its own class.
        def convert_module_declaration(node)
          pass_through(node)
        end

        def convert_rule_declaration(node)
          pass_through(node)
        end

        def convert_assert_statement(node)
          pass_through(node)
        end

        def pass_through(node)
          CoreModel::PassBlock.new(content: Serializer.new.serialize(node), id: anchor_of(node))
        end

        def convert_section(node)
          # A level-0 section that is not the document title (a second `=`
          # line, or one inside a `~~~~` body) is a body section: it keeps
          # its title and its blocks at the first sectioning level.
          CoreModel::SectionElement.new(
            level: node.level.to_i.zero? ? 1 : node.level,
            title: node.title,
            id: anchor_of(node),
            element_attributes: semantic_attributes(node) + declaration_attributes(node) +
                                block_attribute_attributes(node),
            children: convert_all(Array(node.blocks))
          )
        end

        # The declared `type:` of a typed section, as data.
        def semantic_attributes(node)
          Array(node.attributes).map do |attribute|
            CoreModel::ElementAttribute.new(name: attribute.key, value: attribute.value)
          end
        end

        # A paragraph whose only content is an insertion IS the insertion:
        # `<iso-standard.foreword.boilerplate>` stands alone on its line.
        def convert_paragraph_node(node)
          inlines = Array(node.inlines)
          if inlines.size == 1 && inlines.first.is_a?(Model::Insertion)
            [CoreModel::PassBlock.new(content: "<#{inlines.first.target}>\n", id: anchor_of(node))]
          else
            [convert_paragraph(node)]
          end
        end

        def convert_paragraph(node)
          CoreModel::ParagraphBlock.new(
            content: plain_text(node.inlines),
            children: convert_inlines(node.inlines),
            id: anchor_of(node),
            title: node.title
          )
        end

        def convert_term(node)
          CoreModel::Term.new(
            id: node.anchor,
            text: node.text,
            term_type: 'term',
            definition: node.definition,
            source: node.source,
            lang: node.language,
            # A term's body — its free-text definition, notes and examples —
            # travels as typed child nodes, not as a raw string.
            children: convert_all(Array(node.body))
          ).tap do |term|
            term.element_attributes = TermFields.of(node).map do |name, value|
              CoreModel::ElementAttribute.new(name: name, value: value)
            end
          end
        end

        # `review(name: ISO, date: 20170101, from: this.foreword) { … }` is a
        # first-class annotation, which CoreModel already has.
        def convert_review(node)
          CoreModel::AnnotationBlock.new(
            annotation_type: 'review',
            annotation_label: node.argument_value('name'),
            children: convert_all(Array(node.body)),
            element_attributes: Array(node.arguments).filter_map do |argument|
              argument.name && CoreModel::ElementAttribute.new(name: argument.name,
                                                               value: argument.value)
            end,
            id: anchor_of(node)
          )
        end

        def convert_admonition(node)
          CoreModel::AnnotationBlock.new(
            annotation_type: node.admonition_type.downcase,
            content: node.text,
            children: convert_inlines(node.inlines)
          )
        end

        def convert_table(node)
          CoreModel::Table.new(
            cols: column_specs(node),
            rows: Array(node.rows).map do |row|
              CoreModel::TableRow.new(
                header: header_row?(node, row),
                cells: Array(row.cells).map do |cell|
                  CoreModel::TableCell.new(
                    content: cell.text,
                    children: convert_inlines(cell.inlines),
                    alignment: TableCellFormat.alignment(cell.format),
                    vertical_alignment: TableCellFormat.vertical_alignment(cell.format),
                    colspan: TableCellFormat.colspan(cell.format),
                    rowspan: TableCellFormat.rowspan(cell.format),
                    header: TableCellFormat.header?(cell.format),
                    style: TableCellFormat.style(cell.format)
                  )
                end
              )
            end,
            id: anchor_of(node),
            title: node.title
          )
        end

        def column_specs(node)
          specs = Array(node.block_attributes).filter_map do |text|
            next unless text.start_with?('cols')

            text[/cols="([^"]*)"/, 1]
          end
          specs.flat_map { |spec| spec.to_s.split(',') }
        end

        def header_row?(_node, _row)
          false
        end

        def convert_list(node)
          CoreModel::ListBlock.new(
            marker_type: node.ordered ? 'ordered' : 'unordered',
            items: Array(node.items).map do |item|
              CoreModel::ListItem.new(
                content: plain_text(item.inlines),
                children: convert_inlines(item.inlines),
                marker: item.marker
              )
            end,
            id: anchor_of(node),
            title: node.title
          )
        end

        def convert_bibliography(node)
          CoreModel::Bibliography.new(
            entries: Array(node.entries).map do |entry|
              CoreModel::BibliographyEntry.new(
                anchor_name: entry.anchor_name,
                document_id: entry.document_id,
                ref_text: entry.ref_text
              )
            end,
            id: anchor_of(node),
            title: node.title
          )
        end

        def convert_definition(node)
          CoreModel::DefinitionList.new(
            items: [CoreModel::DefinitionItem.new(term: node.term, definitions: [node.definition])],
            id: anchor_of(node),
            title: node.title
          )
        end

        # `--` + `[source,ruby]` is a listing, `++++` + `[stem]` is a stem
        # block, `_____` + `[quote,…]` is a quote. The preceding block
        # attribute line decides, exactly as in AsciiDoc. Any other
        # delimited block — a typed block's `~~~~` body, an unattributed
        # `----`/`====` — keeps its content and its raw delimiter, so the
        # way back can rebuild the same fence instead of dropping it.
        def convert_delimited(node)
          style = style_attributes(node).first.to_s
          children = convert_all(Array(node.blocks))
          block =
            case style
            when 'source', 'listing', 'literal'
              CoreModel::SourceBlock.new(content: node.text, language: language_of(node))
            when 'stem' then CoreModel::StemBlock.new(content: node.text)
            when 'quote' then CoreModel::QuoteBlock.new(content: node.text)
            else
              content_block(node, children)
            end
          block.id = anchor_of(node)
          block.title = node.title
          block.delimiter_type = node.delimiter
          [block]
        end

        # The AsciiDoc-inherited styling attributes of a block's declaration
        # list, in source order. A declaration entry (`type:`, `lang:`) is
        # not a style, so a typed block keeps its role even when the two
        # share a line.
        def style_attributes(node)
          Array(node.block_attributes).flat_map { |text| DeclarationList.attributes(text) }
        end

        def content_block(node, children)
          if Array(node.blocks).empty?
            CoreModel::LiteralBlock.new(content: node.text)
          else
            CoreModel::OpenBlock.new(children: children)
          end
        end

        def language_of(node)
          style_attributes(node)[1]&.strip
        end

        # ---- inline ----

        def convert_inlines(nodes)
          Array(nodes).filter_map { |node| convert_inline(node) }
        end

        def convert_inline(node)
          case node
          when Model::Text then CoreModel::TextContent.new(text: node.text)
          when Model::Bold then styled_inline(CoreModel::BoldElement, node.children)
          when Model::Italic then styled_inline(CoreModel::ItalicElement, node.children)
          when Model::Monospace
            styled_inline(CoreModel::MonospaceElement, node.children)
          when Model::Superscript
            styled_inline(CoreModel::SuperscriptElement, node.children)
          when Model::Subscript
            styled_inline(CoreModel::SubscriptElement, node.children)
          when Model::Link
            CoreModel::LinkElement.new(target: node.target, content: node.target,
                                       children: convert_inlines(node.children))
          when Model::CrossReference
            convert_cross_reference(node)
          when Model::Stem
            CoreModel::StemElement.new(content: node.content, stem_type: 'asciimath')
          when Model::Footnote
            CoreModel::FootnoteElement.new(content: node.content, target: node.note_id)
          when Model::FootnoteReference
            CoreModel::FootnoteReference.new(id: node.target)
          when Model::Interpolation
            CoreModel::SpanElement.new(
              content: node.path,
              element_attributes: [CoreModel::ElementAttribute.new(name: 'interpolate',
                                                                   value: node.path)]
            )
          when Model::RoleSpan
            CoreModel::SpanElement.new(
              content: plain_text(node.inlines),
              children: convert_inlines(node.inlines),
              element_attributes: [CoreModel::ElementAttribute.new(name: 'role', value: node.role)]
            )
          when Model::Entity then CoreModel::TextContent.new(text: "&#{node.name};")
          when Model::Escape then CoreModel::TextContent.new(text: node.text)
          else nil
          end
        end

        # A CoreModel inline carries its flat text in `content` — the field
        # every lane's renderer reads, the engine's Markdown and HTML ports
        # included — and its structured run in `children` for the lanes that
        # can express one. Emitting the children alone leaves the run empty
        # everywhere that reads `content` (#626).
        def styled_inline(klass, children)
          klass.new(content: plain_text(children), children: convert_inlines(children))
        end

        def convert_cross_reference(node)
          target = node.reference
          locality = node.locality
          element = CoreModel::CrossReferenceElement.new(target: target, content: target)
          element.reference_args = [CoreModel::ReferenceArg.new(name: 'locality', value: locality)] if locality
          element
        end

        def plain_text(nodes)
          Array(nodes).map do |node|
            case node
            when Model::Text then node.text.to_s
            when Model::Entity then "&#{node.name};"
            when Model::Escape then node.text.to_s
            when Model::Interpolation then "{ #{node.path} }"
            when Model::Insertion then "<#{node.target}>"
            when Model::CrossReference then "<<#{node.target}>>"
            when Model::Stem then "stem:[#{node.content}]"
            when Model::Footnote then "footnote:[#{node.content}]"
            when Model::FootnoteReference then "footnoteref:[#{node.target}]"
            when Model::RoleSpan then node.text.to_s
            when Model::Link then node.target.to_s
            when Model::Bold, Model::Italic, Model::Monospace,
                 Model::Superscript, Model::Subscript
              plain_text(node.children)
            else ''
            end
          end.join
        end

        def anchor_of(node)
          return nil unless node.is_a?(Model::Base)

          node.id || Array(node.anchors).first
        end
      end
    end
  end
end
