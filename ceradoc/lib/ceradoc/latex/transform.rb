# frozen_string_literal: true

module Ceradoc
  module Latex
    module Transform
      class ToCoreModel
        def self.transform(document)
          new.transform(document)
        end

        def transform(document)
          root = Ceradoc::CoreModel::DocumentElement.new(
            title: document.title,
            children: []
          )
          add_metadata(root, document)
          stack = [[0, root]]
          Array(document.blocks).each do |block|
            if block.type == 'section'
              level = block.level.to_i
              level = 1 if level <= 0
              stack.pop while stack.length > 1 && stack.last[0] >= level
              parent = stack.last[1]
              section = Ceradoc::CoreModel::SectionElement.new(
                level: level, title: block.title, children: []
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

        def add_metadata(root, document)
          metadata = Ceradoc::CoreModel::Metadata.new
          metadata['latex-author'] = document.author if document.author
          metadata['latex-date'] = document.date if document.date
          metadata['latex-documentclass'] = document.documentclass if document.documentclass
          root.attributes = metadata unless metadata.entries.to_a.empty?
        end

        def convert_block(block)
          case block.type
          when 'paragraph'
            Ceradoc::CoreModel::ParagraphBlock.new(
              content: plain_text(block.inlines).strip,
              children: convert_inlines(block.inlines)
            )
          when 'ordered_list', 'unordered_list'
            items = Array(block.items).map do |item|
              item_blocks = Array(item.blocks)
              if item_blocks.all? { |b| b.type == 'paragraph' }
                inlines = item_blocks.flat_map { |b| Array(b.inlines) }
                converted = convert_inlines(inlines)
                text = plain_text(inlines).strip
                Ceradoc::CoreModel::ListItem.new(content: text, children: converted)
              else
                item_children = item_blocks.flat_map { |b| Array(convert_block(b)) }
                Ceradoc::CoreModel::ListItem.new(content: item_blocks_text(item_blocks),
                                                 children: item_children)
              end
            end
            Ceradoc::CoreModel::ListBlock.new(
              marker_type: block.type == 'ordered_list' ? 'ordered' : 'unordered',
              items: items
            )
          when 'quote'
            Ceradoc::CoreModel::QuoteBlock.new(
              children: Array(block.blocks).flat_map { |b| Array(convert_block(b)) }
            )
          when 'verbatim'
            Ceradoc::CoreModel::SourceBlock.new(content: block.content.to_s)
          when 'math'
            Ceradoc::CoreModel::StemBlock.new(content: block.content.to_s, language: 'latex')
          when 'image'
            Ceradoc::CoreModel::Image.new(src: block.src, alt: block.alt, caption: block.caption)
          when 'figure'
            converted = Array(block.blocks).flat_map { |b| Array(convert_block(b)) }
            apply_figure_caption(converted, block.caption, block.label)

          when 'environment'
            Array(block.blocks).flat_map { |b| Array(convert_block(b)) }
          when 'raw_environment'
            raw = "\\begin{#{block.title}}\n#{block.content}\n\\end{#{block.title}}"
            Ceradoc::CoreModel::PassBlock.new(content: raw)
          when 'table'
            if block.rows && !block.rows.empty?
              convert_table(block)
            else
              Ceradoc::CoreModel::Block.new(block_semantic_type: 'table', content: block.content.to_s)
            end
          when 'raw'
            Ceradoc::CoreModel::PassBlock.new(content: block.content.to_s)
          else
            Array(block.blocks).flat_map { |b| Array(convert_block(b)) }
          end
        end

        def apply_figure_caption(converted, caption, label)
          return converted if caption.to_s.empty?

          images = converted.select { |node| node.is_a?(Ceradoc::CoreModel::Image) }
          if images.empty?
            converted + [Ceradoc::CoreModel::ParagraphBlock.new(content: caption)]
          else
            images.each do |image|
              image.caption = caption if image.caption.to_s.empty?
              image.id ||= label if label
            end
            converted
          end
        end

        def convert_table(block)
          rows = Array(block.rows).map do |row|
            cells = Array(row.cells).map do |cell|
              Ceradoc::CoreModel::TableCell.new(
                content: cell.content,
                children: convert_inlines(cell.inlines)
              )
            end
            Ceradoc::CoreModel::TableRow.new(cells: cells)
          end
          Ceradoc::CoreModel::Table.new(rows: rows)
        end

        def convert_inlines(inlines)
          Array(inlines).filter_map do |inline|
            case inline.type
            when 'text'
              Ceradoc::CoreModel::TextContent.new(text: inline.content.to_s)
            when 'bold'
              Ceradoc::CoreModel::BoldElement.new(children: convert_inlines(inline.children))
            when 'italic'
              Ceradoc::CoreModel::ItalicElement.new(children: convert_inlines(inline.children))
            when 'monospace'
              Ceradoc::CoreModel::MonospaceElement.new(children: convert_inlines(inline.children))
            when 'underline'
              Ceradoc::CoreModel::UnderlineElement.new(children: convert_inlines(inline.children))
            when 'strikethrough'
              Ceradoc::CoreModel::StrikethroughElement.new(children: convert_inlines(inline.children))
            when 'smallcaps'
              Ceradoc::CoreModel::SpanElement.new(content: plain_text(inline.children))
            when 'xref'
              Ceradoc::CoreModel::CrossReferenceElement.new(target: inline.target)
            when 'citation'
              Ceradoc::CoreModel::InlineElement.new(format_type: 'citation', target: inline.target,
                                                    content: inline.target)
            when 'link'
              Ceradoc::CoreModel::LinkElement.new(target: inline.target,
                                                  children: convert_inlines(inline.children))
            when 'math'
              Ceradoc::CoreModel::StemElement.new(content: inline.content.to_s, stem_type: 'LaTeX')
            when 'footnote'
              Ceradoc::CoreModel::Footnote.new(content: plain_text(inline.children),
                                               inline_content: [plain_text(inline.children)])
            when 'linebreak'
              Ceradoc::CoreModel::HardLineBreakElement.new
            when 'raw'
              Ceradoc::CoreModel::RawInlineElement.new(content: inline.content.to_s)
            else
              Ceradoc::CoreModel::TextContent.new(text: plain_text([inline]))
            end
          end
        end

        def plain_text(inlines)
          Array(inlines).map do |inline|
            case inline.type
            when 'text', 'raw' then inline.content.to_s
            when 'xref', 'citation', 'link'
              child = plain_text(inline.children)
              child.empty? ? inline.target.to_s : child
            when 'math' then "$#{inline.content}$"
            when 'linebreak' then "\n"
            else plain_text(inline.children)
            end
          end.join
        end

        def item_blocks_text(blocks)
          Array(blocks).map { |b| b.type == 'paragraph' ? plain_text(b.inlines) : b.content.to_s }.join
        end
      end

      class FromCoreModel
        def self.transform(core)
          new.transform(core)
        end

        def transform(core)
          metadata = core.attributes
          metadata = nil unless metadata.is_a?(CoreModel::Metadata)
          Model::Document.new(
            title: core.title,
            author: metadata && metadata['latex-author'],
            date: metadata && metadata['latex-date'],
            documentclass: metadata && metadata['latex-documentclass'],
            blocks: Array(core.children).flat_map { |child| convert_node(child) }
          )
        end

        private

        def convert_node(node)
          case node
          when Ceradoc::CoreModel::SectionElement
            [
              Model::Block.new(type: 'section', level: node.level || 1,
                               title: node.title, inlines: [Model::Inline.new(type: 'text', content: node.title.to_s)]),
              *Array(node.children).flat_map { |child| convert_node(child) }
            ]
          when Ceradoc::CoreModel::ParagraphBlock
            [Model::Block.new(type: 'paragraph', content: paragraph_text(node),
                              inlines: convert_inlines(node.children))]
          when Ceradoc::CoreModel::ListBlock
            items = Array(node.items).map do |item|
              children = Array(item.children).flat_map { |child| convert_node(child) }
              children = [Model::Block.new(type: 'paragraph', content: item.content.to_s)] \
                if children.empty? && !item.content.to_s.empty?
              Model::Block.new(type: 'list_item', blocks: children)
            end
            [Model::Block.new(type: node.marker_type == 'ordered' ? 'ordered_list' : 'unordered_list',
                              items: items)]
          when Ceradoc::CoreModel::QuoteBlock
            [Model::Block.new(type: 'quote',
                              blocks: Array(node.children).flat_map { |child| convert_node(child) })]
          when Ceradoc::CoreModel::SourceBlock
            [Model::Block.new(type: 'verbatim', content: node.content.to_s)]
          when Ceradoc::CoreModel::StemBlock
            [Model::Block.new(type: 'math', content: node.content.to_s)]
          when Ceradoc::CoreModel::Block
            if node.block_semantic_type == 'table'
              [Model::Block.new(type: 'table', content: node.content.to_s)]
            elsif node.content
              [Model::Block.new(type: 'paragraph', content: node.content.to_s)]
            else
              []
            end
          when Ceradoc::CoreModel::Image
            [Model::Block.new(type: 'image', src: node.src, alt: node.alt,
                              caption: node.caption, label: node.id)]
          when Ceradoc::CoreModel::Table
            [latex_table_block(node)]
          when Ceradoc::CoreModel::PassBlock
            [Model::Block.new(type: 'raw', content: node.content.to_s)]
          when Ceradoc::CoreModel::StructuralElement
            Array(node.children).flat_map { |child| convert_node(child) }
          when Ceradoc::CoreModel::TextContent
            [Model::Block.new(type: 'paragraph', content: node.text.to_s)]
          else
            []
          end
        end

        def paragraph_text(node)
          text = node.content.to_s
          text.empty? ? plain_text(convert_inlines(node.children)) : text
        end

        def latex_table_block(node)
          rows = Array(node.rows).map do |row|
            cells = Array(row.cells).map do |cell|
              inlines = convert_inlines(cell.children)
              inlines = [Model::Inline.new(type: 'text', content: cell.content.to_s)] if inlines.empty? && !cell.content.to_s.empty?
              content = cell.content.to_s
              content = plain_text(inlines) if content.empty?
              Model::TableCell.new(content: content, inlines: inlines)
            end
            Model::TableRow.new(cells: cells)
          end
          columns = Array(node.cols).empty? ? nil : Array(node.cols).join
          Model::Block.new(type: 'table', rows: rows, columns: columns)
        end

        def convert_inlines(nodes)
          Array(nodes).flat_map do |node|
            case node
            when Ceradoc::CoreModel::TextContent
              [Model::Inline.new(type: 'text', content: node.text)]
            when String
              [Model::Inline.new(type: 'text', content: node)]
            when Ceradoc::CoreModel::BoldElement
              [Model::Inline.new(type: 'bold', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::ItalicElement
              [Model::Inline.new(type: 'italic', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::MonospaceElement
              [Model::Inline.new(type: 'monospace', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::UnderlineElement
              [Model::Inline.new(type: 'underline', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::StrikethroughElement
              [Model::Inline.new(type: 'strikethrough', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::CrossReferenceElement
              [Model::Inline.new(type: 'xref', target: node.target)]
            when Ceradoc::CoreModel::LinkElement
              [Model::Inline.new(type: 'link', target: node.target,
                                 children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::StemElement
              [Model::Inline.new(type: 'math', content: node.content)]
            when Ceradoc::CoreModel::Footnote
              [Model::Inline.new(type: 'footnote', children: [Model::Inline.new(type: 'text', content: node.content.to_s)])]
            when Ceradoc::CoreModel::HardLineBreakElement
              [Model::Inline.new(type: 'linebreak')]
            when Ceradoc::CoreModel::RawInlineElement
              [Model::Inline.new(type: 'raw', content: node.content.to_s)]
            when Ceradoc::CoreModel::InlineElement
              [Model::Inline.new(type: 'text', content: node.content.to_s)]
            else
              content = node.class.attributes.key?(:content) ? node.content.to_s : node.to_s
              [Model::Inline.new(type: 'text', content: content)]
            end
          end
        end

        def plain_text(inlines)
          Array(inlines).map { |i| i.type == 'text' ? i.content.to_s : plain_text(i.children) }.join
        end
      end
    end
  end
end
