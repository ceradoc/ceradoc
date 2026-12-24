# frozen_string_literal: true

module Ceradoc
  module Odt
    module Transform
      # Odt model -> CoreModel correspondence.
      class ToCoreModel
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
            if block.type == 'heading'
              level = block.level.to_i
              level = 1 if level <= 0
              stack.pop while stack.length > 1 && stack.last[0] >= level
              parent = stack.last[1]
              section = Ceradoc::CoreModel::SectionElement.new(
                level: level, title: block.content, children: []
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
          return unless metadata

          attrs = Ceradoc::CoreModel::Metadata.new
          attrs['odt-title'] = metadata.title if metadata.title
          attrs['odt-creator'] = metadata.creator if metadata.creator
          attrs['odt-description'] = metadata.description if metadata.description
          attrs['odt-language'] = metadata.language if metadata.language
          attrs['odt-date'] = metadata.date if metadata.date
          attrs['odt-subject'] = metadata.subject if metadata.subject
          attrs['odt-keywords'] = Array(metadata.keywords).join(', ') unless Array(metadata.keywords).empty?
          root.attributes = attrs unless attrs.entries.to_a.empty?
        end

        def convert_block(block)
          case block.type
          when 'paragraph'
            Ceradoc::CoreModel::ParagraphBlock.new(
              content: block.content,
              children: convert_inlines(block.inlines)
            )
          when 'list'
            items = Array(block.items).map do |item|
              children = Array(item.blocks).flat_map { |child| Array(convert_block(child)) }
              Ceradoc::CoreModel::ListItem.new(content: item.content, children: children)
            end
            Ceradoc::CoreModel::ListBlock.new(
              marker_type: block.list_style == 'ordered' ? 'ordered' : 'unordered',
              items: items
            )
          when 'table'
            convert_table(block)
          else
            []
          end
        end

        def convert_table(block)
          rows = Array(block.rows).map do |row|
            cells = Array(row.cells).map do |cell|
              children = Array(cell.blocks).flat_map { |child| Array(convert_block(child)) }
              Ceradoc::CoreModel::TableCell.new(
                content: children.map { |child| child.is_a?(Ceradoc::CoreModel::Block) ? child.flat_text : child.content.to_s }.join,
                children: children,
                header: cell.header == true,
                colspan: cell.colspan,
                rowspan: cell.rowspan
              )
            end
            Ceradoc::CoreModel::TableRow.new(cells: cells, header: row.header == true)
          end
          Ceradoc::CoreModel::Table.new(rows: rows)
        end

        def convert_inlines(inlines)
          Array(inlines).flat_map do |inline|
            case inline.type
            when 'text'
              [Ceradoc::CoreModel::TextContent.new(text: inline.content.to_s)]
            when 'bold'
              [Ceradoc::CoreModel::BoldElement.new(children: convert_inlines(inline.children))]
            when 'italic'
              [Ceradoc::CoreModel::ItalicElement.new(children: convert_inlines(inline.children))]
            when 'underline'
              [Ceradoc::CoreModel::UnderlineElement.new(children: convert_inlines(inline.children))]
            when 'monospace'
              [Ceradoc::CoreModel::MonospaceElement.new(children: convert_inlines(inline.children))]
            when 'link'
              [Ceradoc::CoreModel::LinkElement.new(target: inline.target,
                                                   children: convert_inlines(inline.children))]
            when 'linebreak'
              [Ceradoc::CoreModel::HardLineBreakElement.new]
            when 'footnote'
              [Ceradoc::CoreModel::Footnote.new(content: inline.content.to_s,
                                                inline_content: [inline.content.to_s])]
            when 'image'
              [Ceradoc::CoreModel::Image.new(src: inline.target, alt: inline.content, inline: true)]
            else
              []
            end
          end
        end
      end

      # CoreModel -> Odt model correspondence (no ODT writer in this slice).
      class FromCoreModel
        def self.transform(core)
          new.transform(core)
        end

        def transform(core)
          Model::Document.new(
            metadata: metadata_from(core),
            blocks: Array(core.children).flat_map { |child| convert_node(child) }
          )
        end

        private

        def metadata_from(core)
          attrs = core.attributes
          attrs = nil unless attrs.is_a?(Ceradoc::CoreModel::Metadata)
          keywords = attrs && attrs['odt-keywords']
          Model::Metadata.new(
            title: core.title || (attrs && attrs['odt-title']),
            creator: attrs && attrs['odt-creator'],
            description: attrs && attrs['odt-description'],
            language: attrs && attrs['odt-language'],
            date: attrs && attrs['odt-date'],
            subject: attrs && attrs['odt-subject'],
            keywords: keywords ? keywords.to_s.split(',').map(&:strip) : []
          )
        end

        def convert_node(node)
          case node
          when Ceradoc::CoreModel::SectionElement
            heading = Model::Block.new(
              type: 'heading', level: node.level || 1, content: node.title,
              inlines: [Model::Inline.new(type: 'text', content: node.title.to_s)]
            )
            [heading, *Array(node.children).flat_map { |child| convert_node(child) }]
          when Ceradoc::CoreModel::ParagraphBlock
            [Model::Block.new(type: 'paragraph', content: node.content,
                              inlines: convert_inlines(node.children))]
          when Ceradoc::CoreModel::ListBlock
            items = Array(node.items).map do |item|
              blocks = Array(item.children).flat_map { |child| convert_node(child) }
              if blocks.empty? && !item.content.to_s.empty?
                blocks = [Model::Block.new(type: 'paragraph', content: item.content.to_s,
                                           inlines: [Model::Inline.new(type: 'text', content: item.content.to_s)])]
              end
              Model::Block.new(type: 'list_item', blocks: blocks, content: item.content.to_s)
            end
            [Model::Block.new(type: 'list',
                              list_style: node.marker_type == 'ordered' ? 'ordered' : 'unordered',
                              items: items)]
          when Ceradoc::CoreModel::Table
            rows = Array(node.rows).map do |row|
              cells = Array(row.cells).map do |cell|
                blocks = Array(cell.children).flat_map { |child| convert_node(child) }
                if blocks.empty? && !cell.content.to_s.empty?
                  blocks = [Model::Block.new(type: 'paragraph', content: cell.content.to_s,
                                             inlines: [Model::Inline.new(type: 'text', content: cell.content.to_s)])]
                end
                Model::TableCell.new(blocks: blocks, header: cell.header == true,
                                     colspan: cell.colspan, rowspan: cell.rowspan)
              end
              Model::TableRow.new(cells: cells, header: row.header == true)
            end
            [Model::Block.new(type: 'table', rows: rows)]
          when Ceradoc::CoreModel::Image
            [Model::Block.new(
              type: 'paragraph', content: node.alt.to_s,
              inlines: [Model::Inline.new(type: 'image', target: node.src,
                                          content: node.alt.to_s)]
            )]
          when Ceradoc::CoreModel::TextContent
            [Model::Block.new(type: 'paragraph', content: node.text.to_s,
                              inlines: [Model::Inline.new(type: 'text', content: node.text.to_s)])]
          when Ceradoc::CoreModel::StructuralElement
            Array(node.children).flat_map { |child| convert_node(child) }
          else
            []
          end
        end

        def convert_inlines(nodes)
          Array(nodes).flat_map do |node|
            case node
            when Ceradoc::CoreModel::TextContent
              [Model::Inline.new(type: 'text', content: node.text.to_s)]
            when String
              [Model::Inline.new(type: 'text', content: node)]
            when Ceradoc::CoreModel::BoldElement
              [Model::Inline.new(type: 'bold', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::ItalicElement
              [Model::Inline.new(type: 'italic', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::UnderlineElement
              [Model::Inline.new(type: 'underline', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::MonospaceElement
              [Model::Inline.new(type: 'monospace', children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::LinkElement
              [Model::Inline.new(type: 'link', target: node.target,
                                 children: convert_inlines(node.children))]
            when Ceradoc::CoreModel::HardLineBreakElement
              [Model::Inline.new(type: 'linebreak')]
            when Ceradoc::CoreModel::Footnote
              [Model::Inline.new(type: 'footnote', content: node.content.to_s,
                                 children: [Model::Inline.new(type: 'text', content: node.content.to_s)])]
            when Ceradoc::CoreModel::Image
              [Model::Inline.new(type: 'image', target: node.src, content: node.alt.to_s)]
            else
              text = node.is_a?(Ceradoc::CoreModel::Block) ? node.content.to_s : ''
              [Model::Inline.new(type: 'text', content: text)]
            end
          end
        end
      end
    end
  end
end
