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

        def convert_raw_environment(block, **_context)
          Ceradoc::CoreModel::PassBlock.new(
            content: "\\begin{#{block.name}}\n#{block.content}\n\\end{#{block.name}}"
          )
        end

        def convert_raw_block(block, **_context)
          Ceradoc::CoreModel::PassBlock.new(content: block.content.to_s)
        end

        def convert_blocks(blocks, **context)
          Array(blocks).flat_map { |block| Array(dispatch_block(block, **context)) }
        end

        def convert_list(block, **_context)
          items = Array(block.items).map do |item|
            item_blocks = Array(item.blocks)
            if item_blocks.all?(Model::Paragraph)
              inlines = item_blocks.flat_map { |b| Array(b.inlines) }
              Ceradoc::CoreModel::ListItem.new(
                content: plain_text(inlines).strip,
                marker: item.label,
                children: convert_inlines(inlines)
              )
            else
              Ceradoc::CoreModel::ListItem.new(
                content: item_text(item_blocks),
                marker: item.label,
                children: convert_blocks(item_blocks)
              )
            end
          end
          Ceradoc::CoreModel::ListBlock.new(
            marker_type: block.is_a?(Model::OrderedList) ? 'ordered' : 'unordered',
            items: items
          )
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
            cells = Array(row.cells).map do |cell|
              Ceradoc::CoreModel::TableCell.new(
                content: plain_text(cell.inlines).strip,
                children: convert_inlines(cell.inlines)
              )
            end
            Ceradoc::CoreModel::TableRow.new(cells: cells)
          end
          columns = block.columns.to_s.chars
          Ceradoc::CoreModel::Table.new(rows: rows, cols: columns)
        end

        # ---- inline correspondence hooks ----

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
          Ceradoc::CoreModel::BoldElement.new(children: convert_inlines(inline.children))
        end

        def convert_italic(inline)
          Ceradoc::CoreModel::ItalicElement.new(children: convert_inlines(inline.children))
        end

        def convert_monospace(inline)
          Ceradoc::CoreModel::MonospaceElement.new(children: convert_inlines(inline.children))
        end

        def convert_underline(inline)
          Ceradoc::CoreModel::UnderlineElement.new(children: convert_inlines(inline.children))
        end

        def convert_strikethrough(inline)
          Ceradoc::CoreModel::StrikethroughElement.new(children: convert_inlines(inline.children))
        end

        def convert_smallcaps(inline)
          Ceradoc::CoreModel::SpanElement.new(content: plain_text(inline.children))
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
          Ceradoc::CoreModel::LinkElement.new(target: inline.target,
                                              children: convert_inlines(inline.children))
        end

        def convert_inline_math(inline)
          Ceradoc::CoreModel::StemElement.new(content: inline.content.to_s, stem_type: 'LaTeX')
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

        def item_text(blocks)
          blocks.map { |block| block.is_a?(Model::Paragraph) ? plain_text(block.inlines) : block.content.to_s }.join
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
               :convert_list, :convert_image, :convert_table,
               :convert_text, :convert_bold, :convert_italic, :convert_monospace,
               :convert_underline, :convert_strikethrough, :convert_smallcaps,
               :convert_cross_reference, :convert_citation, :convert_link,
               :convert_inline_math, :convert_footnote, :convert_line_break,
               :convert_raw_inline
      end
    end
  end
end
