# frozen_string_literal: true

require 'ceradoc'

module Ceradoc
  module Markdown
    module Transform
      # Transforms Markdown models to CoreModel equivalents
      #
      # This transformer converts the format-specific Markdown model
      # to the canonical CoreModel representation.
      class ToCoreModel
        class << self
          include TextExtraction
          # Transform a Markdown model to CoreModel
          #
          # @param model [Ceradoc::Markdown::Base] Markdown model to transform
          # @return [Ceradoc::CoreModel::Base] CoreModel equivalent
          def transform(model)
            case model
            when Ceradoc::Markdown::Document
              transform_document(model)
            when Ceradoc::Markdown::Heading
              transform_heading(model)
            when Ceradoc::Markdown::Paragraph
              transform_paragraph(model)
            when Ceradoc::Markdown::CodeBlock
              transform_code_block(model)
            when Ceradoc::Markdown::Blockquote
              transform_blockquote(model)
            when Ceradoc::Markdown::List
              transform_list(model)
            when Ceradoc::Markdown::DefinitionList
              transform_definition_list(model)
            when Ceradoc::Markdown::Table
              transform_table(model)
            when Ceradoc::Markdown::Image
              transform_image(model)
            when Ceradoc::Markdown::Link
              transform_link(model)
            when Ceradoc::Markdown::Text
              Ceradoc::CoreModel::TextContent.new(text: model.content)
            when Ceradoc::Markdown::Emphasis
              transform_inline(model, 'italic')
            when Ceradoc::Markdown::Strong
              transform_inline(model, 'bold')
            when Ceradoc::Markdown::Code
              transform_inline(model, 'monospace')
            when Ceradoc::Markdown::Highlight
              transform_inline(model, 'highlight')
            when Ceradoc::Markdown::Strikethrough
              transform_inline(model, 'strikethrough')
            when Ceradoc::Markdown::Footnote
              transform_footnote(model)
            when Ceradoc::Markdown::FootnoteReference
              transform_footnote_reference(model)
            when Ceradoc::Markdown::Abbreviation
              transform_abbreviation(model)
            when Ceradoc::Markdown::HorizontalRule
              transform_horizontal_rule(model)
            when Ceradoc::Markdown::Math
              transform_math(model)
            when Ceradoc::Markdown::Extension
              transform_extension(model)
            when Ceradoc::Markdown::AttributeList
              # Standalone IALs are folded by transform_document; any
              # that reach here have no preceding block to attach to.
              nil
            when Ceradoc::Markdown::Comment
              Ceradoc::CoreModel::CommentBlock.new(content: model.text.to_s)
            when Array
              model.map { |item| transform(item) }
            else
              model
            end
          end

          private

          def transform_document(doc)
            children = []
            Array(doc.blocks).each do |block|
              if block.is_a?(Ceradoc::Markdown::AttributeList)
                # Kramdown semantics: a standalone IAL attaches to the
                # PRECEDING block — fold it into that node's
                # element_attributes instead of materializing
                # ElementAttribute nodes in content position, where the
                # serializer has no rendering for them (#376).
                attach_element_attributes(children.last, element_attributes_from(block, include_id: true))
                next
              end

              node = transform(block)
              next if node.nil?

              attach_element_attributes(node, element_attributes_from(block))
              children << node
            end
            children = prepend_frontmatter(children, doc.frontmatter)

            Ceradoc::CoreModel::DocumentElement.new(
              id: doc.id,
              title: extract_title(doc),
              children: children
            )
          end

          # ElementAttribute list carried by a Markdown model block.
          # For AttributeList blocks (standalone IALs) +id+ IS the IAL
          # id. On other models Base#id is ALSO used natively (footnote
          # definition markers), so only the typed IAL collections
          # count there (#376).
          def element_attributes_from(block, include_id: false)
            return [] unless block.is_a?(Ceradoc::Markdown::Base)

            attrs = []
            attrs << Ceradoc::CoreModel::ElementAttribute.new(name: 'id', value: block.id) if include_id && block.id
            attrs += Array(block.attributes).map do |nv|
              Ceradoc::CoreModel::ElementAttribute.new(name: nv.name, value: nv.value)
            end
            attrs += Array(block.classes).map do |cls|
              Ceradoc::CoreModel::ElementAttribute.new(name: 'class', value: cls)
            end
            attrs
          end

          def attach_element_attributes(target, attrs)
            return if target.nil? || !target.is_a?(Ceradoc::CoreModel::Base) || attrs.empty?

            target.element_attributes = Array(target.element_attributes) + attrs
          end

          # If the Markdown document had raw frontmatter text, parse it
          # via Codec into a typed FrontmatterBlock and prepend it so
          # it participates in the standard block pipeline. Codec is
          # the single source of truth for YAML parsing (DRY/MECE).
          #
          # The block is prepended even when the YAML is malformed —
          # Codec returns an empty FrontmatterBlock in that case, which
          # preserves the signal "frontmatter was present but invalid"
          # for downstream consumers.
          def prepend_frontmatter(children, frontmatter_text)
            return children if frontmatter_text.nil? || frontmatter_text.strip.empty?

            block = Ceradoc::CoreModel::FrontmatterBlock::Codec.from_yaml(frontmatter_text)
            [block, *children]
          end

          def transform_heading(heading)
            Ceradoc::CoreModel::SectionElement.new(
              level: heading.level,
              title: extract_text(heading.text),
              children: []
            )
          end

          def transform_paragraph(para)
            content = extract_text(para.text)

            Ceradoc::CoreModel::ParagraphBlock.new(
              content: content,
              children: para.children.map { |child| transform(child) }
            )
          end

          def transform_code_block(block)
            Ceradoc::CoreModel::SourceBlock.new(
              content: block.code.to_s,
              language: block.language
            )
          end

          def transform_blockquote(blockquote)
            Ceradoc::CoreModel::QuoteBlock.new(
              content: blockquote.content.to_s
            )
          end

          def transform_list(list)
            items = Array(list.items).map do |item|
              nested = item.sublist ? transform_list(item.sublist) : nil
              Ceradoc::CoreModel::ListItem.new(
                content: extract_text(item.text),
                marker: list.ordered ? '1.' : '*',
                nested_list: nested,
                children: aligned_inline_children(item)
              )
            end

            Ceradoc::CoreModel::ListBlock.new(
              marker_type: list.ordered ? 'ordered' : 'unordered',
              items: items
            )
          end

          # Carry inline models (bold, italic, code) parsed from the item
          # text through to the CoreModel item as styled children. The
          # item text is trimmed, so the children are aligned to it —
          # two disagreeing copies of the same run would otherwise let a
          # trailing space survive the parse while the text drops it.
          def aligned_inline_children(item)
            desired = item.text.to_s
            core_children = Array(item.children).map { |child| transform(child) }
            excess = core_children.sum { |child| plain_length(child) } - desired.length
            trim_trailing_whitespace(core_children, excess) if excess.positive?
            core_children
          end

          def plain_length(child)
            case child
            when String then child.length
            when Ceradoc::CoreModel::TextContent then child.text.to_s.length
            else child.flat_text.to_s.length
            end
          end

          def trim_trailing_whitespace(core_children, excess)
            last = core_children.reverse.find { |child| child.is_a?(Ceradoc::CoreModel::TextContent) }
            return unless last&.text.to_s.end_with?(' ' * excess)

            last.text = last.text.to_s[0...-excess]
          end

          def transform_table(table)
            # Convert Markdown table to CoreModel table
            rows = []

            # Add header row if present (GFM tables always lead with one)
            if table.headers.any?
              rows << Ceradoc::CoreModel::TableRow.new(
                header: true,
                cells: table.headers.map do |h|
                  Ceradoc::CoreModel::TableCell.new(content: h.to_s, header: true)
                end
              )
            end

            # Add data rows
            table.rows.each do |row|
              cells = if row.is_a?(Array)
                        row.map { |c| Ceradoc::CoreModel::TableCell.new(content: c.to_s, header: false) }
                      else
                        row.to_s.split(' | ').map do |c|
                          Ceradoc::CoreModel::TableCell.new(content: c.to_s, header: false)
                        end
                      end
              rows << Ceradoc::CoreModel::TableRow.new(cells: cells)
            end

            Ceradoc::CoreModel::Table.new(rows: rows)
          end

          def transform_image(image)
            Ceradoc::CoreModel::Image.new(
              src: image.src,
              alt: image.alt.to_s
            )
          end

          def transform_link(link)
            Ceradoc::CoreModel::LinkElement.new(
              target: link.url,
              content: extract_text(link.text)
            )
          end

          def transform_inline(inline, format_type)
            klass = Ceradoc::CoreModel::InlineElement.format_type_class(format_type)
            klass.new(
              content: extract_text(inline.text)
            )
          end

          def transform_horizontal_rule(_rule)
            Ceradoc::CoreModel::HorizontalRuleBlock.new
          end

          def transform_definition_list(dl)
            items = Array(dl.items).map do |term|
              definitions = Array(term.definitions).map do |defn|
                defn.content.to_s
              end
              Ceradoc::CoreModel::DefinitionItem.new(
                term: term.text.to_s,
                definitions: definitions
              )
            end

            Ceradoc::CoreModel::DefinitionList.new(items: items)
          end

          def transform_footnote(fn)
            Ceradoc::CoreModel::Footnote.new(
              id: fn.id.to_s,
              content: fn.content.to_s,
              backlink: fn.backlink.nil? || fn.backlink
            )
          end

          def transform_footnote_reference(ref)
            Ceradoc::CoreModel::FootnoteReference.new(id: ref.id.to_s)
          end

          def transform_abbreviation(abbr)
            Ceradoc::CoreModel::Abbreviation.new(
              term: abbr.term.to_s,
              definition: abbr.definition.to_s
            )
          end

          def transform_math(math)
            if math.inline?
              Ceradoc::CoreModel::StemElement.new(
                content: math.content.to_s
              )
            else
              Ceradoc::CoreModel::PassBlock.new(
                content: math.content.to_s,
                language: 'latexmath'
              )
            end
          end

          def transform_extension(ext)
            case ext.name.to_sym
            when :toc
              Ceradoc::CoreModel::Toc.new
            when :comment
              Ceradoc::CoreModel::CommentBlock.new(
                content: ext.content.to_s
              )
            when :nomarkdown
              Ceradoc::CoreModel::PassBlock.new(
                content: ext.content.to_s
              )
            else
              # Unknown extensions: preserve content as a generic block
              Ceradoc::CoreModel::ParagraphBlock.new(
                content: ext.content.to_s
              )
            end
          end

          def extract_title(doc)
            # Try to get title from first heading
            first_block = Array(doc.blocks).first
            return extract_text(first_block.text) if first_block.is_a?(Ceradoc::Markdown::Heading)

            nil
          end
        end
      end
    end
  end
end
