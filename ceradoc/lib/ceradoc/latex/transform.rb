# frozen_string_literal: true

module Ceradoc
  module Latex
    module Transform
      # Latex::Model tree → CoreModel tree. Dispatch is on the model class:
      # there is no element `type` string to compare, so an unmodelled
      # element cannot slip through as an untyped node.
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
            if block.is_a?(Model::Section)
              level = block.level.to_i
              level = 1 if level <= 0
              stack.pop while stack.length > 1 && stack.last[0] >= level
              parent = stack.last[1]
              section = Ceradoc::CoreModel::SectionElement.new(
                level: level, title: plain_text(block.inlines), id: block.label, children: []
              )
              parent.children = Array(parent.children) + [section]
              stack << [level, section]
            else
              parent = stack.last[1]
              converted = convert_block(block)
              next unless converted

              parent.children = Array(parent.children) + Array(converted)
            end
          end
          root
        end

        private

        def add_metadata(root, metadata)
          return if metadata.nil?

          entries = METADATA_KEYS.filter_map do |attribute, key|
            value = metadata.public_send(attribute)
            Ceradoc::CoreModel::MetadataEntry.new(key: key, value: value) if value
          end
          root.attributes = Ceradoc::CoreModel::Metadata.new(entries: entries) unless entries.empty?
        end

        def convert_block(block)
          case block
          when Model::Paragraph
            Ceradoc::CoreModel::ParagraphBlock.new(
              content: plain_text(block.inlines).strip,
              children: convert_inlines(block.inlines)
            )
          when Model::OrderedList, Model::UnorderedList
            convert_list(block)
          when Model::QuoteBlock
            Ceradoc::CoreModel::QuoteBlock.new(
              children: convert_blocks(block.blocks)
            )
          when Model::Verbatim
            Ceradoc::CoreModel::SourceBlock.new(content: block.content.to_s, language: block.language)
          when Model::MathBlock
            Ceradoc::CoreModel::StemBlock.new(content: block.content.to_s, language: block.language || 'latex')
          when Model::Image
            convert_image(block)
          when Model::Figure
            apply_figure_caption(convert_blocks(block.blocks), block.caption, block.label)
          when Model::Environment
            convert_blocks(block.blocks)
          when Model::RawEnvironment
            Ceradoc::CoreModel::PassBlock.new(
              content: "\\begin{#{block.name}}\n#{block.content}\n\\end{#{block.name}}"
            )
          when Model::Table
            convert_table(block)
          when Model::RawBlock
            Ceradoc::CoreModel::PassBlock.new(content: block.content.to_s)
          else
            raise ArgumentError, "unmodelled LaTeX block: #{block.class}"
          end
        end

        def convert_blocks(blocks)
          Array(blocks).flat_map { |block| Array(convert_block(block)) }
        end

        def convert_list(block)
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

        def convert_image(block)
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

        def convert_table(block)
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

        def convert_inlines(inlines)
          Array(inlines).filter_map do |inline|
            case inline
            when Model::Text
              Ceradoc::CoreModel::TextContent.new(text: inline.content.to_s)
            when Model::Bold
              Ceradoc::CoreModel::BoldElement.new(children: convert_inlines(inline.children))
            when Model::Italic
              Ceradoc::CoreModel::ItalicElement.new(children: convert_inlines(inline.children))
            when Model::Monospace
              Ceradoc::CoreModel::MonospaceElement.new(children: convert_inlines(inline.children))
            when Model::Underline
              Ceradoc::CoreModel::UnderlineElement.new(children: convert_inlines(inline.children))
            when Model::Strikethrough
              Ceradoc::CoreModel::StrikethroughElement.new(children: convert_inlines(inline.children))
            when Model::Smallcaps
              Ceradoc::CoreModel::SpanElement.new(content: plain_text(inline.children))
            when Model::CrossReference
              Ceradoc::CoreModel::CrossReferenceElement.new(
                target: inline.target, content: inline.target.to_s
              )
            when Model::Citation
              # A citation is its own typed node, not a cross-reference:
              # landing it on CrossReferenceElement is what returned
              # `\cite{key}` from the hub as `\ref{key}` (#615).
              Ceradoc::CoreModel::CitationElement.new(
                keys: citation_keys(inline.target),
                locator: inline.locator,
                content: inline.target.to_s
              )
            when Model::Link
              Ceradoc::CoreModel::LinkElement.new(target: inline.target,
                                                  children: convert_inlines(inline.children))
            when Model::InlineMath
              Ceradoc::CoreModel::StemElement.new(content: inline.content.to_s, stem_type: 'LaTeX')
            when Model::Footnote
              text = plain_text(inline.children)
              Ceradoc::CoreModel::Footnote.new(content: text, inline_content: [text])
            when Model::LineBreak
              Ceradoc::CoreModel::HardLineBreakElement.new
            when Model::RawInline
              Ceradoc::CoreModel::RawInlineElement.new(content: inline.content.to_s)
            else
              raise ArgumentError, "unmodelled LaTeX inline: #{inline.class}"
            end
          end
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
      end

      # CoreModel tree → Latex::Model tree, so the LaTeX serializer only ever
      # sees the LaTeX model (the reverse seam is not its job).
      class FromCoreModel
        def self.transform(core)
          new.transform(core)
        end

        def transform(core)
          Model::Document.new(
            metadata: convert_metadata(core),
            blocks: Array(core.children).flat_map { |child| convert_node(child) }
          )
        end

        private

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

        def convert_node(node)
          case node
          when Ceradoc::CoreModel::SectionElement
            title = node.title.to_s
            [
              Model::Section.new(level: node.level || 1, label: node.id,
                                 inlines: [Model::Text.new(content: title)]),
              *convert_nodes(node.children)
            ]
          when Ceradoc::CoreModel::ParagraphBlock
            [Model::Paragraph.new(inlines: convert_inlines(node.children))]
          when Ceradoc::CoreModel::ListBlock
            convert_list(node)
          when Ceradoc::CoreModel::QuoteBlock
            [Model::QuoteBlock.new(blocks: convert_nodes(node.children))]
          when Ceradoc::CoreModel::SourceBlock
            [Model::Verbatim.new(content: node.content.to_s, language: node.language)]
          when Ceradoc::CoreModel::StemBlock
            [Model::MathBlock.new(content: node.content.to_s, language: node.language)]
          when Ceradoc::CoreModel::Block
            convert_generic_block(node)
          when Ceradoc::CoreModel::Image
            [Model::Image.new(src: node.src, alt: node.alt,
                              caption: caption_from(node.caption), label: node.id)]
          when Ceradoc::CoreModel::Table
            [convert_table(node)]
          when Ceradoc::CoreModel::PassBlock
            [Model::RawBlock.new(content: node.content.to_s)]
          when Ceradoc::CoreModel::StructuralElement
            convert_nodes(node.children)
          when Ceradoc::CoreModel::TextContent
            [Model::Paragraph.new(inlines: [Model::Text.new(content: node.text.to_s)])]
          else
            raise ArgumentError, "unmodelled CoreModel node: #{node.class}"
          end
        end

        def convert_nodes(nodes)
          Array(nodes).flat_map { |node| convert_node(node) }
        end

        # A generic CoreModel::Block carries no structure beyond its text, so
        # it becomes a paragraph — never a fake table or a typed node whose
        # shape the source did not have.
        def convert_generic_block(node)
          return [] if node.content.to_s.empty?

          [Model::Paragraph.new(inlines: [Model::Text.new(content: node.content.to_s)])]
        end

        def convert_list(node)
          items = Array(node.items).map do |item|
            children = convert_nodes(item.children)
            children = [Model::Paragraph.new(inlines: [Model::Text.new(content: item.content.to_s)])] \
              if children.empty? && !item.content.to_s.empty?
            Model::ListItem.new(label: item.marker, blocks: children)
          end
          list = node.marker_type == 'ordered' ? Model::OrderedList : Model::UnorderedList
          [list.new(items: items)]
        end

        def convert_table(node)
          rows = Array(node.rows).map do |row|
            cells = Array(row.cells).map do |cell|
              inlines = convert_inlines(cell.children)
              inlines = [Model::Text.new(content: cell.content.to_s)] if inlines.empty? && !cell.content.to_s.empty?
              Model::TableCell.new(inlines: inlines)
            end
            Model::TableRow.new(cells: cells)
          end
          Model::Table.new(rows: rows, columns: Array(node.cols).join)
        end

        def convert_inlines(nodes)
          Array(nodes).flat_map do |node|
            case node
            when Ceradoc::CoreModel::TextContent
              [Model::Text.new(content: node.text)]
            when String
              [Model::Text.new(content: node)]
            when Ceradoc::CoreModel::BoldElement
              [Model::Bold.new(children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::ItalicElement
              [Model::Italic.new(children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::MonospaceElement
              [Model::Monospace.new(children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::UnderlineElement
              [Model::Underline.new(children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::StrikethroughElement
              [Model::Strikethrough.new(children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::CrossReferenceElement
              [Model::CrossReference.new(target: node.target)]
            when Ceradoc::CoreModel::CitationElement
              # The typed citation comes back out as `\cite`, never `\ref`.
              [Model::Citation.new(target: Array(node.keys).join(','),
                                   locator: node.locator)]
            when Ceradoc::CoreModel::LinkElement
              [Model::Link.new(target: node.target, children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::StemElement
              [Model::InlineMath.new(content: node.content)]
            when Ceradoc::CoreModel::Footnote, Ceradoc::CoreModel::FootnoteElement
              [Model::Footnote.new(children: [Model::Text.new(content: node.content.to_s)])]
            when Ceradoc::CoreModel::HardLineBreakElement
              [Model::LineBreak.new]
            when Ceradoc::CoreModel::RawInlineElement
              [Model::RawInline.new(content: node.content.to_s)]
            when Ceradoc::CoreModel::InlineElement
              [Model::Text.new(content: node.content.to_s)]
            else
              raise ArgumentError, "unmodelled CoreModel inline: #{node.class}"
            end
          end
        end

        def caption_from(caption)
          caption.nil? ? nil : Model::Caption.new(inlines: [Model::Text.new(content: caption.to_s)])
        end
      end
    end
  end
end
