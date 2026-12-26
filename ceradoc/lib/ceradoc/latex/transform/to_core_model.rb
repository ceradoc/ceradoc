# frozen_string_literal: true

module Ceradoc
  module Latex
    module Transform
      # Latex::Model tree -> CoreModel tree. Dispatch is on the model class
      # through the declared correspondence table (see {Correspondence}):
      # there is no element `type` string to compare, so an unmodelled element
      # cannot slip through as an untyped node.
      class ToCoreModel
        # CoreModel::Metadata keys for the LaTeX document declarations
        # CoreModel has no typed slot of its own for. Declared once: both
        # transform directions read this table, so a key can never be
        # misspelled at one end and silently dropped at the other.
        METADATA_KEYS = {
          author: 'latex-author',
          date: 'latex-date',
          document_class: 'latex-documentclass'
        }.freeze

        # Single-column alignment letters a `tabular` preamble uses, and the
        # CoreModel alignment name each one means.
        COLUMN_ALIGNMENTS = {
          'l' => 'left',
          'c' => 'center',
          'r' => 'right'
        }.freeze

        def self.transform(document)
          new.transform(document)
        end

        def transform(document)
          root = Ceradoc::CoreModel::DocumentElement.new(
            title: document.metadata&.title,
            children: []
          )
          add_metadata(root, document.metadata)
          stack = [[0, root]]
          Array(document.blocks).each do |block|
            converted = dispatch_block(block, stack: stack)
            next unless converted

            parent = stack.last[1]
            parent.children = Array(parent.children) + Array(converted)
          end
          root
        end

        private

        # Blocks (and sections) are dispatched through the declared table.
        # The sectioning hook receives the heading stack; other hooks ignore
        # the context.
        def dispatch_block(block, **context)
          hook = Correspondence.to_core(block.class)
          raise ArgumentError, "unmodelled LaTeX block: #{block.class}" unless hook

          public_send(hook, block, **context)
        end

        def add_metadata(root, metadata)
          return if metadata.nil?

          entries = METADATA_KEYS.filter_map do |attribute, key|
            value = metadata.public_send(attribute)
            Ceradoc::CoreModel::MetadataEntry.new(key: key, value: value) if value
          end
          root.attributes = Ceradoc::CoreModel::Metadata.new(entries: entries) unless entries.empty?
        end

        # ---- block correspondence hooks ----

        # Sectioning commands open a nesting level: pop the stack to the new
        # parent, attach the section there and push the new level. Returning
        # nil tells the block loop the attachment already happened.
        def convert_section(block, stack: nil, **_context)
          raise ArgumentError, "unmodelled LaTeX block: #{block.class}" if stack.nil?

          level = block.level.to_i
          level = 1 if level <= 0
          stack.pop while stack.length > 1 && stack.last[0] >= level
          parent = stack.last[1]
          section = Ceradoc::CoreModel::SectionElement.new(
            level: level, title: plain_text(block.inlines), id: block.label, children: []
          )
          parent.children = Array(parent.children) + [section]
          stack << [level, section]
          nil
        end

        def convert_paragraph(block, **_context)
          Ceradoc::CoreModel::ParagraphBlock.new(
            content: plain_text(block.inlines).strip,
            children: convert_inlines(block.inlines)
          )
        end

        def convert_quote_block(block, **_context)
          Ceradoc::CoreModel::QuoteBlock.new(
            children: convert_blocks(block.blocks)
          )
        end

        def convert_verbatim(block, **_context)
          Ceradoc::CoreModel::SourceBlock.new(content: block.content.to_s, language: block.language)
        end

        def convert_math_block(block, **_context)
          Ceradoc::CoreModel::StemBlock.new(content: block.content.to_s,
                                            language: block.language || 'latex')
        end

        def convert_figure(block, **_context)
          apply_figure_caption(convert_blocks(block.blocks), block.caption, block.label)
        end

        def convert_environment(block, **_context)
          convert_blocks(block.blocks)
        end

        # The parser's RawEnvironment content is the exact source span
        # between the opening tag and `\end{…}`, so the delimiters are
        # restored without adding whitespace the author did not write.
        def convert_raw_environment(block, **_context)
          Ceradoc::CoreModel::PassBlock.new(
            content: "\\begin{#{block.name}}#{block.content}\\end{#{block.name}}"
          )
        end

        def convert_raw_block(block, **_context)
          Ceradoc::CoreModel::PassBlock.new(content: block.content.to_s)
        end

        def convert_blocks(blocks, **context)
          Array(blocks).flat_map { |block| Array(dispatch_block(block, **context)) }
        end

        def convert_list(block, **_context)
          Ceradoc::CoreModel::ListBlock.new(
            marker_type: block.is_a?(Model::OrderedList) ? 'ordered' : 'unordered',
            items: Array(block.items).map { |item| convert_list_item(item) }
          )
        end

        # A `\item` holds its own prose plus any blocks attached to it. A
        # nested list environment goes to the canonical `nested_list` slot
        # every other lane reads and the engine renders; the remaining
        # blocks stay its children. (The first list is the nested one; a
        # second stays an attached block, exactly as the HTML lane does.)
        def convert_list_item(item)
          blocks = Array(item.blocks)
          nested = blocks.find { |block| list_block?(block) }
          blocks = blocks.reject { |block| block.equal?(nested) } if nested

          if blocks.all?(Model::Paragraph)
            inlines = blocks.flat_map { |block| Array(block.inlines) }
            Ceradoc::CoreModel::ListItem.new(
              content: plain_text(inlines).strip,
              marker: item.label,
              children: convert_inlines(inlines),
              nested_list: nested && convert_list(nested)
            )
          else
            Ceradoc::CoreModel::ListItem.new(
              content: item_text(blocks),
              marker: item.label,
              children: convert_blocks(blocks),
              nested_list: nested && convert_list(nested)
            )
          end
        end

        def list_block?(block)
          block.is_a?(Model::OrderedList) || block.is_a?(Model::UnorderedList)
        end

        # A description environment is a definition list: the `\item[Term]`
        # label is the term and the item body is the definition.
        def convert_description_list(block, **_context)
          items = Array(block.items).map do |item|
            Ceradoc::CoreModel::DefinitionItem.new(
              term: item.label,
              terms: item.label.to_s.empty? ? [] : [item.label],
              definitions: definition_texts(item.blocks)
            )
          end
          Ceradoc::CoreModel::DefinitionList.new(items: items)
        end

        # One definition per paragraph block; a non-paragraph body (a quote,
        # a nested list) contributes its flat text as one definition.
        def definition_texts(blocks)
          blocks = Array(blocks)
          return [item_text(blocks).strip] unless blocks.all?(Model::Paragraph)

          blocks.map { |block| plain_text(block.inlines).strip }
        end

        def convert_image(block, **_context)
          Ceradoc::CoreModel::Image.new(
            src: block.src,
            alt: block.alt,
            caption: caption_text(block.caption),
            id: block.label
          )
        end

        def apply_figure_caption(converted, caption, label)
          return converted if caption.nil?

          images = converted.grep(Ceradoc::CoreModel::Image)
          if images.empty?
            converted + [Ceradoc::CoreModel::ParagraphBlock.new(content: caption_text(caption))]
          else
            images.each do |image|
              image.caption = caption_text(caption) if image.caption.to_s.empty?
              image.id ||= label if label
            end
            converted
          end
        end

        def convert_table(block, **_context)
          rows = Array(block.rows).map do |row|
            cells = Array(row.cells).map { |cell| convert_table_cell(cell) }
            Ceradoc::CoreModel::TableRow.new(cells: cells)
          end
          columns = block.columns.to_s.chars
          Ceradoc::CoreModel::Table.new(rows: rows, cols: columns)
        end

        # A `\multicolumn{span}{spec}{content}` cell becomes a CoreModel
        # cell carrying its typed `colspan` and the alignment the column
        # spec names, so the span is a table property rather than raw text.
        def convert_table_cell(cell)
          multi = Array(cell.inlines).find { |inline| inline.is_a?(Model::Multicolumn) }
          if multi
            Ceradoc::CoreModel::TableCell.new(
              content: plain_text(multi.children).strip,
              children: convert_inlines(multi.children),
              colspan: multi.colspan,
              alignment: column_alignment(multi.column_spec)
            )
          else
            Ceradoc::CoreModel::TableCell.new(
              content: plain_text(cell.inlines).strip,
              children: convert_inlines(cell.inlines)
            )
          end
        end

        def column_alignment(spec)
          column = spec.to_s.chars.find { |char| COLUMN_ALIGNMENTS.key?(char) }
          COLUMN_ALIGNMENTS[column]
        end

        # ---- inline correspondence hooks ----

        # A CoreModel inline carries its flat text in `content` — the field
        # every lane's renderer reads, the engine's Markdown and HTML ports
        # included — and its structured run in `children` for the lanes that
        # can express one. Emitting the children alone leaves the run empty
        # everywhere that reads `content` (#626).
        def styled_inline(klass, children)
          klass.new(content: plain_text(children), children: convert_inlines(children))
        end

        def convert_inlines(inlines)
          Array(inlines).filter_map do |inline|
            hook = Correspondence.to_core(inline.class)
            raise ArgumentError, "unmodelled LaTeX inline: #{inline.class}" unless hook

            public_send(hook, inline)
          end
        end

        def convert_text(inline)
          Ceradoc::CoreModel::TextContent.new(text: inline.content.to_s)
        end

        def convert_bold(inline)
          styled_inline(Ceradoc::CoreModel::BoldElement, inline.children)
        end

        def convert_italic(inline)
          styled_inline(Ceradoc::CoreModel::ItalicElement, inline.children)
        end

        def convert_monospace(inline)
          styled_inline(Ceradoc::CoreModel::MonospaceElement, inline.children)
        end

        def convert_underline(inline)
          styled_inline(Ceradoc::CoreModel::UnderlineElement, inline.children)
        end

        def convert_strikethrough(inline)
          styled_inline(Ceradoc::CoreModel::StrikethroughElement, inline.children)
        end

        # Small caps travels as a role-tagged span (the same shape the RST
        # lane uses for interpreted-text roles): the span name is the
        # format-neutral slot, the role attribute is what lets the LaTeX
        # lane write `\textsc` back instead of flat text.
        def convert_smallcaps(inline)
          Ceradoc::CoreModel::SpanElement.new(
            content: plain_text(inline.children),
            children: convert_inlines(inline.children),
            element_attributes: [Ceradoc::CoreModel::ElementAttribute.new(name: 'role',
                                                                          value: 'smallcaps')]
          )
        end

        def convert_cross_reference(inline)
          Ceradoc::CoreModel::CrossReferenceElement.new(
            target: inline.target, content: inline.target.to_s
          )
        end

        # A citation is its own typed node, not a cross-reference: landing it
        # on CrossReferenceElement is what returned `\cite{key}` from the hub
        # as `\ref{key}` (#615).
        def convert_citation(inline)
          Ceradoc::CoreModel::CitationElement.new(
            keys: citation_keys(inline.target),
            locator: inline.locator,
            content: inline.target.to_s
          )
        end

        def convert_link(inline)
          # `\url{…}` has no labelled run: its own target is the text.
          text = plain_text(inline.children)
          text = inline.target.to_s if text.empty?
          Ceradoc::CoreModel::LinkElement.new(target: inline.target, content: text,
                                              children: convert_inlines(inline.children))
        end

        def convert_inline_math(inline)
          Ceradoc::CoreModel::StemElement.new(content: inline.content.to_s, stem_type: 'LaTeX')
        end

        # A `\multicolumn` outside a table grid has no span to apply; its
        # content still reaches the hub as a plain span.
        def convert_multicolumn(inline)
          Ceradoc::CoreModel::SpanElement.new(content: plain_text(inline.children))
        end

        def convert_footnote(inline)
          text = plain_text(inline.children)
          Ceradoc::CoreModel::Footnote.new(content: text, inline_content: [text])
        end

        def convert_line_break(_inline)
          Ceradoc::CoreModel::HardLineBreakElement.new
        end

        def convert_raw_inline(inline)
          Ceradoc::CoreModel::RawInlineElement.new(content: inline.content.to_s)
        end

        # Flat text of an inline run — the rendering every CoreModel string
        # attribute needs. Single implementation: the model carries inline
        # content only, never a second copy of the text.
        def plain_text(inlines)
          Array(inlines).map do |inline|
            case inline
            when Model::Text, Model::RawInline then inline.content.to_s
            when Model::InlineMath then "$#{inline.content}$"
            when Model::CrossReference, Model::Citation then inline.target.to_s
            when Model::Link
              child = plain_text(inline.children)
              child.empty? ? inline.target.to_s : child
            when Model::LineBreak then "\n"
            else plain_text(inline.children)
            end
          end.join
        end

        # Flat text of an item's attached blocks — the rendering
        # ListItem#content needs. A block container contributes the text of
        # its own blocks rather than a `content` it does not have (#626).
        def item_text(blocks)
          blocks.map do |block|
            case block
            when Model::Paragraph then plain_text(block.inlines)
            when Model::BlockContainer then item_text(Array(block.blocks))
            when Model::Verbatim, Model::MathBlock, Model::RawBlock, Model::RawEnvironment
              block.content.to_s
            else ''
            end
          end.join
        end

        # `\cite{a,b}` cites two entries: the key list is comma separated
        # in the source (a BibTeX key cannot contain a comma), and the hub
        # carries each cited entry as its own key.
        def citation_keys(target)
          target.to_s.split(',').map(&:strip).reject(&:empty?)
        end

        def caption_text(caption)
          caption.nil? ? nil : plain_text(caption.inlines)
        end

        # The correspondence-declared hooks are the dispatch surface: the
        # table names them, so they stay public to the dispatcher.
        public :convert_section, :convert_paragraph, :convert_quote_block,
               :convert_verbatim, :convert_math_block, :convert_figure,
               :convert_environment, :convert_raw_environment, :convert_raw_block,
               :convert_list, :convert_description_list, :convert_image, :convert_table,
               :convert_text, :convert_bold, :convert_italic, :convert_monospace,
               :convert_underline, :convert_strikethrough, :convert_smallcaps,
               :convert_cross_reference, :convert_citation, :convert_link,
               :convert_multicolumn,
               :convert_inline_math, :convert_footnote, :convert_line_break,
               :convert_raw_inline
      end
    end
  end
end
