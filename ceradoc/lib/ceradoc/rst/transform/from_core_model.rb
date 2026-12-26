# frozen_string_literal: true

module Ceradoc
  module Rst
    module Transform
      # CoreModel -> RST model.
      #
      # Typed both ways: dispatch is by CoreModel CLASS (`case/when` on the
      # node), never by sniffing a semantic-type string. The only strings
      # read back are the ones {ToCoreModel} writes as data.
      class FromCoreModel
        # Pygments' lexer name for a Python console session; a SourceBlock
        # in that language round-trips as a doctest block.
        DOCTEST_LANGUAGE = 'pycon'
        SPAN_ATTRIBUTE_ROLE = 'role'
        SPAN_ATTRIBUTE_SUBSTITUTION = 'substitution'
        OPTION_ATTRIBUTE_NAMES = %w[directive argument].freeze

        def self.transform(core)
          new.transform(core)
        end

        # @param core [Ceradoc::CoreModel::Base]
        # @return [Ceradoc::Rst::Model::Document]
        def transform(core)
          # A document title takes the first adornment position: sections
          # start one below it (see Model.adornment_for).
          titled = !core.title.to_s.strip.empty?
          @adornment_offset = titled ? 1 : 0
          document = Model::Document.new(blocks: [])
          document.title = title_node(core) if titled
          document.blocks = field_list(core.attributes) + convert_blocks(body_children(core))
          document
        end

        private

        # A format that models the document title as a level-1 section
        # (Markdown's `# Title`) reaches the hub as both `title` and a
        # SectionElement. Emitting both would print the title twice, so the
        # duplicate leading section is dropped when it restates the title.
        def body_children(core)
          children = Array(core.children)
          first = children.first
          return children unless title_restated?(core.title, first)

          children.drop(1)
        end

        def title_restated?(title, node)
          return false unless node.is_a?(CoreModel::SectionElement)

          node.level.to_i == 1 && node.title.to_s == title.to_s && Array(node.children).empty?
        end

        def title_node(core)
          Model::Title.new(
            text: core.title.to_s,
            children: [Model::Text.new(text: core.title.to_s)],
            adornment: Model::ADORNMENTS.first
          )
        end

        # Document metadata round-trips as the leading docinfo field list.
        def field_list(metadata)
          return [] unless metadata.is_a?(CoreModel::Metadata)

          fields = Array(metadata.entries).map do |entry|
            Model::Field.new(
              name: entry.key,
              value: entry.value.to_s,
              children: [Model::Text.new(text: entry.value.to_s)]
            )
          end
          fields.empty? ? [] : [Model::FieldList.new(fields: fields)]
        end

        def convert_blocks(nodes)
          Array(nodes).flat_map do |node|
            converted = Array(convert_node(node))
            anchor = anchor_target(node)
            anchor && !converted.empty? ? [anchor, *converted] : converted
          end
        end

        # ToCoreModel folds an internal target (`.. _id:`) into the id of
        # the block it anchors. Write the target back before that block so
        # the anchor survives the hub. A Footnote's id is its label, not an
        # anchor, so it is not written as a target.
        def anchor_target(node)
          return nil unless node.is_a?(CoreModel::Base)
          return nil if node.is_a?(CoreModel::Footnote)

          id = node.id.to_s
          id.empty? ? nil : Model::Target.new(name: id)
        end

        def convert_node(node)
          case node
          when CoreModel::SectionElement
            [section(node)]
          when CoreModel::DocumentElement, CoreModel::PreambleElement, CoreModel::HeaderElement
            convert_blocks(node.children)
          when CoreModel::ParagraphBlock
            [paragraph(node)]
          when CoreModel::ListBlock
            [list(node)]
          when CoreModel::DefinitionList
            [definition_list(node)]
          when CoreModel::QuoteBlock
            [Model::BlockQuote.new(blocks: block_content(node))]
          when CoreModel::VerseBlock
            [line_block(node)]
          when CoreModel::LiteralBlock
            [Model::LiteralBlock.new(content: node.content.to_s)]
          when CoreModel::SourceBlock
            [source_block(node)]
          when CoreModel::ListingBlock
            [Model::LiteralBlock.new(content: node.content.to_s, language: node.language,
                                     directive: 'code')]
          when CoreModel::StemBlock
            [Model::Directive.new(name: 'math', blocks: [], content: node.content.to_s)]
          when CoreModel::HorizontalRuleBlock
            [Model::Transition.new(adornment: '-')]
          when CoreModel::Image
            [image(node)]
          when CoreModel::Table
            [table(node)]
          when CoreModel::Footnote
            [Model::Footnote.new(label: node.id, content: node.content,
                                 children: convert_inlines(node.inline_content))]
          when CoreModel::Bibliography
            bibliography(node)
          when CoreModel::Toc
            [Model::Directive.new(name: 'contents')]
          when CoreModel::CommentBlock, CoreModel::CommentLine
            [Model::Comment.new(text: node.content.to_s)]
          when CoreModel::AnnotationBlock
            [Model::Directive.new(
              name: node.annotation_type.to_s.empty? ? 'note' : node.annotation_type,
              argument: node.annotation_label,
              options: directive_options(node),
              blocks: block_content(node)
            )]
          when CoreModel::OpenBlock
            [Model::Directive.new(
              name: directive_name(node) || 'container',
              argument: directive_argument(node),
              options: directive_options(node),
              blocks: block_content(node)
            )]
          when CoreModel::ExampleBlock, CoreModel::SidebarBlock, CoreModel::AbstractBlock
            [Model::BlockQuote.new(blocks: block_content(node))]
          when CoreModel::PassBlock
            [Model::RawBlock.new(content: node.content.to_s)]
          when CoreModel::TextContent, CoreModel::InlineElement
            [paragraph(node)]
          else
            raise ArgumentError, "no RST mapping for #{node.class}"
          end
        end

        def section(node)
          level = node.level || 1
          Model::Section.new(
            level: level,
            title: node.title.to_s,
            children: [Model::Text.new(text: node.title.to_s)],
            blocks: convert_blocks(node.children),
            adornment: Model.adornment_for(level, offset: @adornment_offset)
          )
        end

        def paragraph(node)
          children = Array(node.children).empty? ? [] : convert_inlines(node.children)
          text = node.content.to_s
          text = plain_text(children) if text.empty?
          Model::Paragraph.new(text: text, children: children.empty? ? text_nodes(text) : children)
        end

        def text_nodes(text)
          text.to_s.empty? ? [] : [Model::Text.new(text: text.to_s)]
        end

        def list(node)
          items = Array(node.items).map { |item| list_item(node, item) }
          if node.marker_type == 'ordered'
            Model::EnumeratedList.new(enumerator: items.first&.marker, items: items)
          else
            Model::BulletList.new(items: items)
          end
        end

        # A ListItem's CoreModel children mix inlines (its own text) with
        # attached blocks; the nested_list slot carries a nested list.
        def list_item(list_node, item)
          inlines, blocks = Array(item.children).partition { |child| inline_node?(child) }
          text = item.content.to_s
          text = plain_text(inlines) if text.empty?
          Model::ListItem.new(
            marker: item.marker || (list_node.marker_type == 'ordered' ? '1.' : '-'),
            text: text,
            children: inlines.empty? ? text_nodes(text) : convert_inlines(inlines),
            blocks: convert_blocks(blocks) + nested_list_blocks(item)
          )
        end

        def nested_list_blocks(item)
          item.nested_list.nil? ? [] : [list(item.nested_list)]
        end

        def inline_node?(node)
          node.is_a?(CoreModel::TextContent) || node.is_a?(CoreModel::InlineElement)
        end

        def definition_list(node)
          Model::DefinitionList.new(
            items: Array(node.items).map do |item|
              Model::DefinitionTerm.new(
                text: item.term.to_s,
                children: term_children(item),
                definitions: definition_blocks(item)
              )
            end
          )
        end

        # Typed term/definition children, when the lane carried them, keep
        # inline markup and block structure instead of flattening to the
        # plain strings in `term`/`definitions`.
        def term_children(item)
          raw = Array(item.term_children)
          children = raw.any? ? convert_inlines(raw) : []
          children.empty? ? text_nodes(item.term.to_s) : children
        end

        def definition_blocks(item)
          children = Array(item.definition_children)
          return [Model::Definition.new(blocks: convert_blocks(children))] if children.any? && children.all?(CoreModel::Block)

          Array(item.definitions).map do |text|
            Model::Definition.new(blocks: [paragraph_text(text.to_s)])
          end
        end

        # Formats differ on whether a block carries its text in `content`
        # or in typed children: prefer the children, fall back to content.
        def block_content(node)
          children = convert_blocks(node.children)
          return children unless children.empty?
          return [] if node.content.to_s.strip.empty?

          [paragraph_text(node.content.to_s)]
        end

        def inline_children(node)
          children = convert_inlines(node.children)
          children.empty? ? text_nodes(inline_text(node)) : children
        end

        def paragraph_text(text)
          Model::Paragraph.new(text: text.to_s, children: text_nodes(text))
        end

        def line_block(node)
          content = node.content.to_s
          lines = content.empty? ? Array(node.lines).map(&:to_s) : content.split("\n")
          Model::LineBlock.new(
            lines: lines.map { |text| Model::LineBlockLine.new(text: text, children: text_nodes(text)) }
          )
        end

        def source_block(node)
          return Model::DoctestBlock.new(content: node.content.to_s) if node.language == DOCTEST_LANGUAGE

          if node.language.to_s.empty?
            Model::LiteralBlock.new(content: node.content.to_s)
          else
            Model::LiteralBlock.new(content: node.content.to_s, language: node.language,
                                    directive: 'code')
          end
        end

        def image(node)
          options = []
          %w[width height].each do |name|
            value = node.public_send(name)
            options.push(Model::DirectiveOption.new(name: name, value: value)) if value
          end
          caption = node.caption.to_s
          Model::Directive.new(
            name: caption.empty? ? 'image' : 'figure',
            argument: node.src,
            options: options,
            blocks: caption.empty? ? [] : [paragraph_text(caption)]
          )
        end

        def table(node)
          rows = Array(node.rows).map do |row|
            Model::TableRow.new(
              header: row.header,
              cells: Array(row.cells).map do |cell|
                Model::TableCell.new(
                  text: cell.content.to_s,
                  children: text_nodes(cell.content.to_s),
                  colspan: cell.colspan || 1
                )
              end
            )
          end
          Model::GridTable.new(rows: rows, header_rows: rows.count(&:header))
        end

        def bibliography(node)
          Array(node.entries).map do |entry|
            text = entry.ref_text.to_s.empty? ? entry.anchor_name.to_s : entry.ref_text.to_s
            Model::Citation.new(
              label: entry.anchor_name,
              content: text,
              children: text_nodes(text)
            )
          end
        end

        def directive_name(node)
          attribute_value(node, 'directive')
        end

        def directive_argument(node)
          attribute_value(node, 'argument')
        end

        # Directive options survive the hub as element attributes; the two
        # names the RST lifter uses for the directive's own identity are not
        # options.
        def directive_options(node)
          options = Array(node.element_attributes).reject do |attr|
            OPTION_ATTRIBUTE_NAMES.include?(attr.name)
          end
          options.map { |attr| Model::DirectiveOption.new(name: attr.name, value: attr.value) }
        end

        def attribute_value(node, name)
          Array(node.element_attributes).find { |attr| attr.name == name }&.value
        end

        # ---- inline ----

        def convert_inlines(nodes)
          Array(nodes).flat_map do |node|
            case node
            when String
              text_nodes(node)
            when CoreModel::TextContent
              text_nodes(node.text)
            when CoreModel::BoldElement
              [Model::Strong.new(children: inline_children(node))]
            when CoreModel::ItalicElement
              [Model::Emphasis.new(children: inline_children(node))]
            when CoreModel::MonospaceElement
              [Model::Literal.new(text: inline_text(node))]
            when CoreModel::LinkElement
              [Model::Reference.new(text: inline_text(node), target: node.target,
                                    children: text_nodes(inline_text(node)))]
            when CoreModel::CrossReferenceElement
              cross_reference(node)
            when CoreModel::FootnoteElement
              [Model::FootnoteReference.new(label: node.target || node.id)]
            when CoreModel::SpanElement
              span(node)
            when CoreModel::StemElement
              [Model::InterpretedText.new(role: 'math', text: node.content.to_s,
                                          children: text_nodes(node.content))]
            when CoreModel::RawInlineElement
              text_nodes(node.content.to_s)
            when CoreModel::HardLineBreakElement, CoreModel::LineBreakElement
              text_nodes(' ')
            when CoreModel::InlineElement
              text_nodes(inline_text(node))
            else
              text_nodes(plain_text([node]))
            end
          end
        end
        # An interpreted-text role survives the hub as a `role` element
        # `substitution` one — both are typed ElementAttribute entries.

        def span(node)
          text = inline_text(node)
          case span_attribute(node, SPAN_ATTRIBUTE_SUBSTITUTION)
          when nil then interpreted_span(node, text)
          else Model::SubstitutionReference.new(name: text)
          end
        end

        def interpreted_span(node, text)
          Model::InterpretedText.new(
            role: span_attribute(node, SPAN_ATTRIBUTE_ROLE),
            text: text,
            children: text_nodes(text)
          )
        end

        def span_attribute(node, name)
          Array(node.element_attributes).find { |attr| attr.name == name }&.value
        end

        def phrase_reference(node)
          [Model::Reference.new(text: node.target.to_s, children: text_nodes(node.target))]
        end

        def citation_reference(node)
          [Model::CitationReference.new(label: node.target.to_s)]
        end

        # A cross-reference comes back as whichever RST construct it was:
        # an interpreted-text role when the role travelled with it, a
        # citation reference when it carries a named argument, and a
        # hyperlink phrase reference otherwise.
        def cross_reference(node)
          role = span_attribute(node, SPAN_ATTRIBUTE_ROLE)
          if role
            return [Model::InterpretedText.new(role: role, text: node.target.to_s,
                                               children: text_nodes(node.target))]
          end

          Array(node.reference_args).empty? ? phrase_reference(node) : citation_reference(node)
        end

        def inline_text(node)
          content = node.content.to_s
          content.empty? ? plain_text(node.children) : content
        end

        # Flattens CoreModel inline nodes to plain text.
        def plain_text(nodes)
          Array(nodes).map do |node|
            case node
            when String then node
            when CoreModel::TextContent then node.text.to_s
            when CoreModel::LinkElement then node.content.to_s
            when CoreModel::Image then node.alt.to_s
            when CoreModel::InlineElement
              node.content.to_s.empty? ? plain_text(node.children) : node.content.to_s
            else
              node.class.attributes.key?(:content) ? node.content.to_s : plain_text(node.children)
            end
          end.join
        end
      end
    end
  end
end
