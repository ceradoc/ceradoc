# frozen_string_literal: true

module Ceradoc
  module Latex
    module Transform
      # CoreModel tree -> Latex::Model tree, so the LaTeX serializer only ever
      # sees the LaTeX model (the reverse seam is not its job). Dispatch is on
      # the CoreModel class through the declared correspondence table (see
      # {Correspondence}).
      class FromCoreModel
        def self.transform(core)
          new.transform(core)
        end

        def transform(core)
          hook = Correspondence.from_core(core.class)
          return public_send(hook, core) if hook == :convert_document

          # Historical behaviour for a non-document root: read it as a
          # document frame (its metadata and children become the document).
          document_from(core)
        end

        private

        def document_from(core)
          Model::Document.new(
            metadata: convert_metadata(core),
            blocks: convert_nodes(core.children)
          )
        end

        def convert_document(core, **_context)
          document_from(core)
        end

        def convert_metadata(core)
          Model::Metadata.new(
            title: core.title,
            **read_metadata_entries(core.attributes)
          )
        end

        # Inverse of ToCoreModel::METADATA_KEYS — the same table, so a
        # renamed key cannot silently drop a value.
        def read_metadata_entries(metadata)
          return {} unless metadata.is_a?(Ceradoc::CoreModel::Metadata)

          ToCoreModel::METADATA_KEYS.each_with_object({}) do |(attribute, key), attrs|
            entry = Array(metadata.entries).find { |candidate| candidate.key == key }
            attrs[attribute] = entry&.value if entry
          end
        end

        # ---- node correspondence hooks ----

        def convert_node(node)
          hook = Correspondence.from_core(node.class)
          raise ArgumentError, "unmodelled CoreModel node: #{node.class}" unless hook

          public_send(hook, node)
        end

        def convert_nodes(nodes)
          Array(nodes).flat_map { |node| convert_node(node) }
        end

        def convert_section(node, **_context)
          title = node.title.to_s
          [
            Model::Section.new(level: node.level || 1, label: node.id,
                               inlines: [Model::Text.new(content: title)]),
            *convert_nodes(node.children)
          ]
        end

        def convert_paragraph(node, **_context)
          [Model::Paragraph.new(inlines: convert_inlines(node.children))]
        end

        def convert_quote_block(node, **_context)
          [Model::QuoteBlock.new(blocks: convert_nodes(node.children))]
        end

        def convert_source_block(node, **_context)
          [Model::Verbatim.new(content: node.content.to_s, language: node.language)]
        end

        def convert_stem_block(node, **_context)
          [Model::MathBlock.new(content: node.content.to_s, language: node.language)]
        end

        def convert_definition_list(node, **_context)
          items = Array(node.items).map do |item|
            blocks = Array(item.definitions).map do |definition|
              Model::Paragraph.new(inlines: [Model::Text.new(content: definition.to_s)])
            end
            Model::ListItem.new(label: item.term, blocks: blocks)
          end
          [Model::DescriptionList.new(items: items)]
        end

        # A generic CoreModel::Block carries no structure beyond its text, so
        # it becomes a paragraph — never a fake table or a typed node whose
        # shape the source did not have.
        def convert_block(node, **_context)
          return [] if node.content.to_s.empty?

          [Model::Paragraph.new(inlines: [Model::Text.new(content: node.content.to_s)])]
        end

        # A PassBlock is passthrough source: its content reaches the
        # serializer verbatim as a raw block, never reread as prose (#633).
        def convert_pass_block(node, **_context)
          [Model::RawBlock.new(content: node.content.to_s)]
        end

        def convert_image(node, **_context)
          [Model::Image.new(src: node.src, alt: node.alt,
                            caption: caption_from(node.caption), label: node.id)]
        end

        def convert_table(node, **_context)
          rows = Array(node.rows).map do |row|
            cells = Array(row.cells).map { |cell| convert_table_cell(cell) }
            Model::TableRow.new(cells: cells)
          end
          Model::Table.new(rows: rows, columns: Array(node.cols).join)
        end

        # A cell with a `colspan` goes back to a `\multicolumn` cell; the
        # column spec is rebuilt from the alignment (default centred).
        def convert_table_cell(cell)
          inlines = convert_inlines(cell.children)
          inlines = [Model::Text.new(content: cell.content.to_s)] if inlines.empty? && !cell.content.to_s.empty?
          if cell.colspan.to_i.positive?
            inlines = [Model::Multicolumn.new(colspan: cell.colspan.to_i,
                                              column_spec: column_spec(cell.alignment),
                                              children: inlines)]
          end
          Model::TableCell.new(inlines: inlines)
        end

        def column_spec(alignment)
          { 'left' => 'l', 'center' => 'c', 'right' => 'r' }.fetch(alignment.to_s, 'c')
        end

        def convert_structural_element(node, **_context)
          convert_nodes(node.children)
        end

        def convert_text_content(node, inline: false, **_context)
          if inline
            [Model::Text.new(content: node.text)]
          else
            [Model::Paragraph.new(inlines: [Model::Text.new(content: node.text.to_s)])]
          end
        end

        def convert_list(node, **_context)
          items = Array(node.items).map do |item|
            children = convert_item_children(item) + nested_list_blocks(item)
            children = [Model::Paragraph.new(inlines: [Model::Text.new(content: item.content.to_s)])] \
              if children.empty? && !item.content.to_s.empty?
            Model::ListItem.new(label: item.marker, blocks: children)
          end
          list = node.marker_type == 'ordered' ? Model::OrderedList : Model::UnorderedList
          [list.new(items: items)]
        end

        # A list item's children are an inline run (the shape the HTML and
        # LaTeX lanes produce for item text) or attached blocks. Converting
        # an inline run through the block dispatch leaves an inline model in
        # the item's +blocks+ collection, which the serializer refuses; the
        # run becomes one paragraph instead.
        def convert_item_children(item)
          Array(item.children).chunk_while { |before, after| inline_node?(before) == inline_node?(after) }
                              .flat_map do |run|
            if inline_node?(run.first)
              [Model::Paragraph.new(inlines: convert_inlines(run))]
            else
              convert_nodes(run)
            end
          end
        end

        def inline_node?(node)
          node.is_a?(String) || node.is_a?(Ceradoc::CoreModel::TextContent) ||
            node.is_a?(Ceradoc::CoreModel::InlineElement)
        end

        # A nested list lives in the canonical `nested_list` slot, not among
        # the item's children, so it is read back as its own environment
        # (#626).
        def nested_list_blocks(item)
          item.nested_list.nil? ? [] : convert_nodes([item.nested_list])
        end

        # ---- inline correspondence hooks ----

        def convert_inlines(nodes)
          Array(nodes).flat_map do |node|
            if node.is_a?(String)
              [Model::Text.new(content: node)]
            else
              dispatch_inline(node)
            end
          end
        end

        def dispatch_inline(node)
          hook = Correspondence.from_core(node.class)
          raise ArgumentError, "unmodelled CoreModel inline: #{node.class}" unless hook

          public_send(hook, node, inline: true)
        end

        def convert_bold(node, **_context)
          [Model::Bold.new(children: inline_children(node))]
        end

        def convert_italic(node, **_context)
          [Model::Italic.new(children: inline_children(node))]
        end

        def convert_monospace(node, **_context)
          [Model::Monospace.new(children: inline_children(node))]
        end

        def convert_underline(node, **_context)
          [Model::Underline.new(children: inline_children(node))]
        end

        def convert_strikethrough(node, **_context)
          [Model::Strikethrough.new(children: inline_children(node))]
        end

        # A span is either the role-tagged small-caps run LaTeX itself
        # writes (`\textsc`) or an opaque span from another lane, whose
        # text is all the LaTeX model can carry.
        def convert_span(node, **_context)
          if smallcaps_span?(node)
            [Model::Smallcaps.new(children: inline_children(node))]
          else
            [Model::Text.new(content: node.content.to_s)]
          end
        end

        def smallcaps_span?(node)
          Array(node.element_attributes).any? do |attribute|
            attribute.name == 'role' && attribute.value == 'smallcaps'
          end
        end

        def convert_cross_reference(node, **_context)
          [Model::CrossReference.new(target: node.target)]
        end

        # The typed citation comes back out as `\cite`, never `\ref`.
        def convert_citation(node, **_context)
          [Model::Citation.new(target: Array(node.keys).join(','),
                               locator: node.locator)]
        end

        # A bare `\url{…}` has no label: its CoreModel link content is the
        # target itself and its children are empty. Keeping that link
        # label-less lets the serializer write `\url` back instead of the
        # equivalent `\href{target}{target}`, so the first and second parse
        # agree. A lane that carries a real label in `content` only (no
        # structured children) still gets that label written as the
        # `\href` argument.
        def convert_link(node, **_context)
          children = convert_inlines(node.children)
          children = [Model::Text.new(content: node.content.to_s)] if children.empty? && !node.content.to_s.empty? && node.content.to_s != node.target.to_s
          [Model::Link.new(target: node.target, children: children)]
        end

        def convert_stem(node, **_context)
          [Model::InlineMath.new(content: node.content)]
        end

        def convert_footnote(node, **_context)
          [Model::Footnote.new(children: [Model::Text.new(content: node.content.to_s)])]
        end

        def convert_line_break(_node, **_context)
          [Model::LineBreak.new]
        end

        def convert_raw_inline(node, **_context)
          [Model::RawInline.new(content: node.content.to_s)]
        end

        def convert_inline_element(node, **_context)
          [Model::Text.new(content: node.content.to_s)]
        end

        def caption_from(caption)
          caption.nil? ? nil : Model::Caption.new(inlines: [Model::Text.new(content: caption.to_s)])
        end

        # The inline run of a node, from its children where the source lane
        # declared them. A lane that carries only flat text (AsciiDoc and
        # Markdown do) leaves the children empty, and its text still has to
        # reach the LaTeX model — otherwise `\textbf{x}` written from `*x*`
        # comes back as `\textbf{}` (#626).
        def inline_children(node)
          children = convert_inlines(node.children)
          return children unless children.empty?
          return children if node.content.to_s.empty?

          [Model::Text.new(content: node.content.to_s)]
        end

        # The correspondence-declared hooks are the dispatch surface: the
        # table names them, so they stay public to the dispatcher.
        public :convert_document, :convert_section, :convert_paragraph,
               :convert_list, :convert_definition_list, :convert_quote_block, :convert_source_block,
               :convert_stem_block, :convert_block, :convert_pass_block,
               :convert_image, :convert_table,
               :convert_structural_element, :convert_text_content,
               :convert_span,
               :convert_bold, :convert_italic, :convert_monospace,
               :convert_underline, :convert_strikethrough, :convert_cross_reference,
               :convert_citation, :convert_link, :convert_stem, :convert_footnote,
               :convert_line_break, :convert_raw_inline, :convert_inline_element
      end
    end
  end
end
