# frozen_string_literal: true

module Ceradoc
  module Rst
    module Transform
      # RST model -> CoreModel.
      #
      # Typed both ways: every construct maps onto a CoreModel CLASS. There
      # is no string-sniffed `block_semantic_type` and no `format_type`
      # escape hatch — the only strings written are ones CoreModel declares
      # as data (a list's marker_type, a source block's language, a link's
      # target). Dispatch is on the model class through the declared
      # correspondence table (see {Correspondence}).
      class ToCoreModel
        # Inline roles that mean "a cross-reference to a document anchor".
        XREF_ROLES = %w[ref doc eq term refnum].freeze

        # Admonition directives map onto the typed AnnotationBlock, which is
        # CoreModel's editorial-note node.
        ADMONITION_DIRECTIVES = %w[
          attention caution danger error hint important note tip warning seealso
        ].freeze

        # Pygments' lexer name for an interactive Python session: a doctest
        # block IS a Python console transcript, so that is what its
        # SourceBlock#language says.
        DOCTEST_LANGUAGE = 'pycon'

        def self.transform(document)
          new.transform(document)
        end

        # @param document [Ceradoc::Rst::Model::Document]
        # @return [Ceradoc::CoreModel::DocumentElement]
        def transform(document)
          root = CoreModel::DocumentElement.new(
            title: document.title&.text,
            children: []
          )
          blocks = Array(document.blocks)
          root.attributes = metadata(blocks.shift) if blocks.first.is_a?(Model::FieldList)
          root.children = convert_blocks(blocks)
          root
        end

        private

        # A leading field list is the reStructuredText docinfo block: its
        # fields become the document's typed Metadata.
        def metadata(field_list)
          CoreModel::Metadata.new(
            entries: Array(field_list.fields).map do |field|
              CoreModel::MetadataEntry.new(key: field.name, value: field.value.to_s)
            end
          )
        end

        # An internal target (`.. _name:`) anchors the block after it; an
        # internal target with no following block keeps its source spelling
        # rather than being dropped.
        def convert_blocks(blocks)
          out = []
          pending_target = nil
          Array(blocks).each do |node|
            if internal_target?(node)
              pending_target = node.name
              next
            end

            converted = convert_block(node)
            next if converted.nil?

            Array(converted.is_a?(Array) ? converted : [converted]).each do |child|
              child.id ||= pending_target if pending_target && child.is_a?(CoreModel::Base)
              out.push(child)
            end
            pending_target = nil
          end
          out.push(CoreModel::PassBlock.new(content: ".. _#{pending_target}:")) if pending_target
          out
        end

        def internal_target?(node)
          node.is_a?(Model::Target) && node.uri.nil? && !node.name.to_s.empty?
        end

        # Blocks are dispatched through the declared correspondence table:
        # there is no element `type` string to compare, so an unmodelled
        # block cannot slip through as an untyped node.
        def convert_block(node)
          hook = Correspondence.to_core(node.class)
          raise ArgumentError, "no CoreModel mapping for #{node.class}" unless hook

          public_send(hook, node)
        end

        # ---- block correspondence hooks ----

        def convert_section(node)
          CoreModel::SectionElement.new(
            level: node.level, title: node.title, children: convert_blocks(node.blocks)
          )
        end

        def convert_paragraph(node)
          CoreModel::ParagraphBlock.new(
            content: node.text, children: convert_inlines(node.children)
          )
        end

        def convert_transition(_node)
          CoreModel::HorizontalRuleBlock.new
        end

        def convert_bullet_list(node)
          list_block('unordered', node.items)
        end

        def convert_enumerated_list(node)
          list_block('ordered', node.items)
        end

        # A doctest block IS a Python console transcript, so that is the
        # language its SourceBlock declares.
        def convert_doctest_block(node)
          CoreModel::SourceBlock.new(content: node.content, language: DOCTEST_LANGUAGE)
        end

        def convert_footnote(node)
          CoreModel::Footnote.new(
            id: node.label, content: node.content, inline_content: [plain_text(node.children)]
          )
        end

        def convert_citation(node)
          CoreModel::Bibliography.new(
            entries: [CoreModel::BibliographyEntry.new(anchor_name: node.label,
                                                       ref_text: node.content)]
          )
        end

        def convert_substitution_definition(node)
          CoreModel::PassBlock.new(content: ".. |#{node.name}| #{node.directive}:: #{node.argument}")
        end

        # An external target is a reference definition CoreModel has no node
        # for; keep the source spelling instead of dropping it.
        def convert_target(node)
          CoreModel::PassBlock.new(content: ".. _#{node.name}: #{node.uri}")
        end

        def convert_comment(node)
          CoreModel::CommentBlock.new(content: node.text)
        end

        def list_block(marker_type, items)
          CoreModel::ListBlock.new(
            marker_type: marker_type,
            items: Array(items).map do |item|
              CoreModel::ListItem.new(
                marker: item.marker,
                content: item.text,
                children: convert_inlines(item.children) + convert_blocks(item.blocks)
              )
            end
          )
        end

        def convert_block_quote(node)
          CoreModel::QuoteBlock.new(children: convert_blocks(node.blocks))
        end

        def convert_definition_list(node)
          CoreModel::DefinitionList.new(
            items: Array(node.items).map do |term|
              CoreModel::DefinitionItem.new(
                term: term.text,
                terms: [term.text],
                term_children: convert_inlines(term.children),
                definitions: term.definitions.flat_map { |definition| definition_bodies(definition) },
                definition_children: term.definitions.flat_map { |definition| convert_blocks(definition.blocks) }
              )
            end
          )
        end

        def definition_bodies(definition)
          bodies = Array(definition.blocks).grep(Model::Paragraph).map(&:text)
          bodies.empty? ? [''] : bodies
        end

        # A field list outside the docinfo position is a definition list
        # whose terms are field names.
        def convert_field_list(node)
          CoreModel::DefinitionList.new(
            items: Array(node.fields).map do |field|
              CoreModel::DefinitionItem.new(
                term: field.name,
                terms: [field.name],
                term_children: [CoreModel::TextContent.new(text: field.name.to_s)],
                definitions: [field.value.to_s],
                definition_children: field_value_blocks(field) + convert_blocks(field.blocks)
              )
            end
          )
        end

        # The field's value is the first definition block; its inline
        # children carry any markup the value had.
        def field_value_blocks(field)
          children = convert_inlines(field.children)
          return [] if field.value.to_s.empty? && children.empty?

          [CoreModel::ParagraphBlock.new(content: field.value.to_s, children: children)]
        end

        # A line block preserves explicit line breaks; VerseBlock is the
        # CoreModel node carrying that semantics. Only the text is carried:
        # a verse block is line-structured, not inline-structured, so other
        # lanes read `content`/`lines` and never have to walk children.
        def convert_line_block(node)
          lines = Array(node.lines).map(&:text)
          CoreModel::VerseBlock.new(content: lines.join("\n"), lines: lines)
        end

        def convert_literal_block(node)
          return CoreModel::SourceBlock.new(content: node.content, language: node.language) if node.language

          CoreModel::LiteralBlock.new(content: node.content)
        end

        def convert_directive(node)
          case node.name
          when 'image', 'figure'
            image_directive(node)
          when 'contents', 'toc'
            CoreModel::Toc.new
          when 'title'
            CoreModel::ParagraphBlock.new(content: node.argument.to_s)
          when *ADMONITION_DIRECTIVES
            CoreModel::AnnotationBlock.new(
              annotation_type: node.name,
              annotation_label: node.argument,
              element_attributes: directive_attributes(node),
              children: convert_blocks(node.blocks)
            )
          else
            CoreModel::OpenBlock.new(
              title: node.name,
              element_attributes: directive_attributes(node),
              children: convert_blocks(node.blocks)
            )
          end
        end

        def image_directive(node)
          alt = option_value(node.options, 'alt')
          CoreModel::Image.new(
            src: node.argument.to_s,
            alt: alt || node.argument.to_s,
            width: option_value(node.options, 'width'),
            height: option_value(node.options, 'height'),
            caption: option_value(node.options, 'caption') || figure_caption(node),
            element_attributes: directive_options(node.options)
          )
        end

        def figure_caption(node)
          Array(node.blocks).grep(Model::Paragraph).map(&:text).first
        end

        def directive_attributes(node)
          attrs = [CoreModel::ElementAttribute.new(name: 'directive', value: node.name)]
          attrs.push(CoreModel::ElementAttribute.new(name: 'argument', value: node.argument)) if node.argument
          attrs.concat(directive_options(node.options))
        end

        def directive_options(options)
          Array(options).map do |option|
            CoreModel::ElementAttribute.new(name: option.name, value: option.value)
          end
        end

        def option_value(options, name)
          Array(options).find { |option| option.name == name }&.value
        end

        # GridTable and SimpleTable reach this hook through the ancestor
        # walk: a table's rows are read the same way either way.
        def convert_table(node)
          CoreModel::Table.new(
            rows: Array(node.rows).each_with_index.map do |row, index|
              header = index < node.header_rows.to_i
              CoreModel::TableRow.new(
                header: header,
                cells: Array(row.cells).map do |cell|
                  CoreModel::TableCell.new(
                    content: cell.text,
                    colspan: cell.colspan,
                    header: header,
                    children: convert_inlines(cell.children)
                  )
                end
              )
            end
          )
        end

        # Inlines are dispatched through the same declared table.
        def convert_inlines(nodes)
          Array(nodes).filter_map do |node|
            hook = Correspondence.to_core(node.class)
            raise ArgumentError, "no CoreModel mapping for #{node.class}" unless hook

            public_send(hook, node)
          end
        end

        # ---- inline correspondence hooks ----

        def convert_text(node)
          CoreModel::TextContent.new(text: node.text)
        end

        def convert_emphasis(node)
          emphasis_like(CoreModel::ItalicElement, node)
        end

        def convert_strong(node)
          emphasis_like(CoreModel::BoldElement, node)
        end

        def convert_literal(node)
          CoreModel::MonospaceElement.new(content: node.text)
        end

        def convert_interpreted_text(node)
          interpreted(node)
        end

        def convert_reference(node)
          reference(node)
        end

        def convert_footnote_reference(node)
          CoreModel::FootnoteElement.new(id: node.label, target: node.label, content: node.label)
        end

        # A citation is a cross-reference with a named argument — the shape
        # CoreModel documents for citation edges. That typed argument is what
        # tells it apart from a hyperlink on the way back.
        def convert_citation_reference(node)
          CoreModel::CrossReferenceElement.new(
            target: node.label, content: node.label,
            reference_args: [CoreModel::ReferenceArg.new(name: 'citation', value: node.label)]
          )
        end

        def convert_substitution_reference(node)
          CoreModel::SpanElement.new(
            content: node.name,
            element_attributes: [CoreModel::ElementAttribute.new(name: 'substitution',
                                                                 value: node.name)]
          )
        end

        def convert_inline_target(node)
          CoreModel::SpanElement.new(content: '', id: node.name)
        end

        def interpreted(node)
          if XREF_ROLES.include?(node.role.to_s)
            return CoreModel::CrossReferenceElement.new(
              target: node.text, content: node.text,
              element_attributes: role_attribute(node.role)
            )
          end

          CoreModel::SpanElement.new(
            content: node.text, element_attributes: role_attribute(node.role)
          )
        end

        # The role travels as a typed element attribute so it survives the
        # hub whatever class the node maps onto.
        def role_attribute(role)
          return [] if role.to_s.empty?

          [CoreModel::ElementAttribute.new(name: 'role', value: role)]
        end

        # Emphasis-like inlines carry their text in BOTH `content` and typed
        # `children`: the hub's own flatteners read `children`, while other
        # formats' serializers read `content`.
        def emphasis_like(klass, node)
          klass.new(content: plain_text(node.children), children: convert_inlines(node.children))
        end

        def reference(node)
          return CoreModel::LinkElement.new(target: node.target, content: node.text) if node.target

          CoreModel::CrossReferenceElement.new(target: node.text, content: node.text)
        end

        # Flattens typed inline nodes to plain text (CoreModel#content
        # strings, footnote inline_content).
        def plain_text(inlines)
          Array(inlines).map do |node|
            case node
            when Model::Text, Model::Literal, Model::InterpretedText, Model::Reference
              node.text.to_s
            when Model::Emphasis, Model::Strong
              plain_text(node.children)
            when Model::FootnoteReference, Model::CitationReference
              "[#{node.label}]"
            when Model::SubstitutionReference
              "|#{node.name}|"
            else
              ''
            end
          end.join
        end

        # The correspondence-declared hooks are the dispatch surface: the
        # table names them, so they stay public to the dispatcher.
        public :convert_section, :convert_paragraph, :convert_transition,
               :convert_bullet_list, :convert_enumerated_list,
               :convert_definition_list, :convert_field_list, :convert_block_quote,
               :convert_line_block, :convert_literal_block, :convert_doctest_block,
               :convert_directive, :convert_footnote, :convert_citation,
               :convert_substitution_definition, :convert_target, :convert_comment,
               :convert_table,
               :convert_text, :convert_emphasis, :convert_strong, :convert_literal,
               :convert_interpreted_text, :convert_reference,
               :convert_footnote_reference, :convert_citation_reference,
               :convert_substitution_reference, :convert_inline_target
      end
    end
  end
end
