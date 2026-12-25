# frozen_string_literal: true

require 'uniword'

module Ceradoc
  module Docx
    module Transform
      # Transforms CoreModel to OOXML document via Uniword Builder.
      #
      # Follows the hub-and-spoke architecture: CoreModel elements are
      # dispatched to handler methods that produce Uniword OOXML objects.
      # The resulting DocumentRoot is serialized to .docx format.
      #
      # @example Convert CoreModel to DOCX file
      #   Ceradoc::Docx::Transform::FromCoreModel.transform_to_file(core, "output.docx")
      #
      # @example Get Uniword DocumentRoot
      #   doc = Ceradoc::Docx::Transform::FromCoreModel.transform(core)
      #   doc.save("output.docx")
      class FromCoreModel
        class << self
          # Transform a CoreModel document to a Uniword DocumentRoot
          #
          # @param core [Ceradoc::CoreModel::Base] CoreModel document
          # @return [Uniword::Wordprocessingml::DocumentRoot] OOXML document
          def transform(core)
            new.transform(core)
          end

          # Transform a CoreModel document and save to .docx file
          #
          # @param core [Ceradoc::CoreModel::Base] CoreModel document
          # @param path [String] output file path
          # @return [void]
          def transform_to_file(core, path)
            doc = transform(core)
            doc.save(path)
          end
        end

        def transform(core)
          return transform_array(core) if core.is_a?(Array)

          hook = Correspondence.from_core(core.class)
          hook ? public_send(hook, core) : core
        end

        private

        def transform_structural_element(element)
          transform_document(element)
        end

        def transform_document(element)
          doc = Uniword::Builder::DocumentBuilder.new
          doc.title(element.title) if element.title

          FrontmatterCoreProperties.apply(doc, FrontmatterCoreProperties.extract(element))

          footnotes = transform_children(element.children, doc)
          attach_footnotes(footnotes, doc)

          doc.build
        end

        def transform_block(block)
          semantic = block.resolve_semantic_type
          case semantic
          when :page_break
            build_page_break
          when :comment
            nil
          else
            build_ooxml_paragraph(block)
          end
        end

        def transform_annotation_block(annotation)
          para = Uniword::Wordprocessingml::Paragraph.new
          type_run = Uniword::Wordprocessingml::Run.new
          type_run.text = Uniword::Wordprocessingml::Text.new(
            content: "#{annotation.annotation_type}: "
          )
          type_run.properties = Uniword::Wordprocessingml::RunProperties.new
          type_run.properties.bold = Uniword::Properties::Bold.new

          text_run = Uniword::Wordprocessingml::Run.new
          text_run.text = Uniword::Wordprocessingml::Text.new(content: annotation.flat_text)

          para.runs << type_run
          para.runs << text_run
          para
        end

        def transform_list(list_block)
          build_ooxml_list(list_block)
        end

        def transform_table(table)
          build_ooxml_table(table)
        end

        def transform_image(image)
          build_ooxml_image(image)
        end

        def transform_inline(inline)
          build_ooxml_run(inline)
        end

        def transform_array(elements)
          elements.map { |e| transform(e) }
        end

        # Helper to transform children into builder calls. Returns the
        # CoreModel::Footnote definitions encountered (including ones
        # nested in sections) so the caller can attach a footnotes part.
        def transform_children(children, builder)
          return [] unless children

          footnotes = []
          children.each do |child|
            case child
            when Ceradoc::CoreModel::Footnote
              footnotes << child
            when Ceradoc::CoreModel::StructuralElement
              footnotes.concat(add_section_to_builder(child, builder))
            when Ceradoc::CoreModel::AnnotationBlock
              add_annotation_to_builder(child, builder)
            when Ceradoc::CoreModel::Block
              add_block_to_builder(child, builder)
            when Ceradoc::CoreModel::ListBlock
              add_list_to_builder(child, builder)
            when Ceradoc::CoreModel::Table
              add_table_to_builder(child, builder)
            when Ceradoc::CoreModel::Image
              add_image_to_builder(child, builder)
            end
          end
          footnotes
        end

        def add_section_to_builder(element, builder)
          level = element.heading_level
          builder.heading(element.title, level: level) if element.title

          transform_children(element.children, builder)
        end

        def add_block_to_builder(block, builder)
          case block.resolve_semantic_type
          when :page_break
            builder.page_break
          else
            add_paragraph_to_builder(block, builder)
          end
        end

        def add_annotation_to_builder(annotation, builder)
          text = "#{annotation.annotation_type}: #{annotation.flat_text}"
          builder.paragraph do |p|
            p << Uniword::Builder.text(text, bold: true)
          end
        end

        def add_paragraph_to_builder(block, builder)
          content = block.renderable_content

          if content.is_a?(Array) && content.any? { |c| !c.is_a?(Ceradoc::CoreModel::TextContent) }
            builder.paragraph do |p|
              content.each do |child|
                case child
                when Ceradoc::CoreModel::TextContent
                  p << child.text
                when String
                  p << child
                when Ceradoc::CoreModel::InlineElement
                  p << build_inline_text(child)
                when Ceradoc::CoreModel::FootnoteReference
                  p << build_ooxml_footnote_reference(child)
                end
              end
            end
          else
            text = content.is_a?(Array) ? content.join : content.to_s
            builder.paragraph(text)
          end
        end

        def add_list_to_builder(list_block, builder)
          if list_block.marker_type == 'ordered'
            builder.numbered_list do |list|
              list_block.items.each { |item| add_list_item_to_builder(item, list) }
            end
          else
            builder.bullet_list do |list|
              list_block.items.each { |item| add_list_item_to_builder(item, list) }
            end
          end
        end

        # List items carry the same inline children paragraphs do — push
        # styled runs (bold/italic/links) rather than the flattened text
        # (#321).
        def add_list_item_to_builder(item, list)
          list.item do |para|
            content_runs(item.renderable_content).each { |run| para << run }
          end
        end

        def add_table_to_builder(table, builder)
          builder.table do |t|
            table.rows.each do |row|
              t.row do |r|
                # TableRowBuilder#header_row is broken upstream (calls a
                # nonexistent table_header= setter), so set the persisted
                # w:tblHeader property on the row model directly
                if row.header
                  r.model.properties = Uniword::Wordprocessingml::TableRowProperties.new(
                    tbl_header: Uniword::Wordprocessingml::ValInt.new(value: 1)
                  )
                end
                row.cells.each do |cell|
                  if nested_cell_blocks?(cell)
                    r.cell do |c|
                      append_cell_blocks_to_builder(c, cell.children)
                    end
                  else
                    r.cell(text: cell.flat_text)
                  end
                end
              end
            end
          end
        end

        def add_image_to_builder(image, builder)
          if image.src && File.exist?(image.src)
            builder.image(image.src, alt_text: image.alt || '')
          else
            builder.paragraph("[Image: #{image.alt || image.src}]")
          end
        end

        # Build OOXML objects directly (low-level)

        def build_heading(text, level:)
          para = Uniword::Wordprocessingml::Paragraph.new
          para.properties = Uniword::Wordprocessingml::ParagraphProperties.new
          para.properties.style = Uniword::Properties::StyleReference.new(
            value: "Heading#{level}"
          )
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: text)
          para.runs << run
          para
        end

        def build_ooxml_paragraph(block)
          para = Uniword::Wordprocessingml::Paragraph.new
          para.runs.concat(content_runs(block.renderable_content))
          para.id = block.id if block.id
          para
        end

        # Convert CoreModel inline content to OOXML runs. Shared by the
        # paragraph and list-item paths so styling survives both.
        def content_runs(content)
          runs = []
          if content.is_a?(Array)
            content.each do |child|
              case child
              when Ceradoc::CoreModel::TextContent
                runs << plain_run(child.text)
              when Ceradoc::CoreModel::InlineElement
                runs << build_ooxml_run(child)
              when Ceradoc::CoreModel::FootnoteReference
                runs << build_ooxml_footnote_reference(child)
              end
            end
          else
            runs << plain_run(content.to_s)
          end
          runs
        end

        def plain_run(text)
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: text)
          run
        end

        def build_ooxml_run(inline)
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: inline.content.to_s)

          props = Uniword::Wordprocessingml::RunProperties.new

          # resolve_format_type covers typed subclasses (BoldElement etc.)
          # that carry no explicit format_type attribute
          case inline.resolve_format_type
          when 'bold'
            props.bold = Uniword::Properties::Bold.new
          when 'italic'
            props.italic = Uniword::Properties::Italic.new
          when 'underline'
            props.underline = Uniword::Properties::Underline.new
          when 'strikethrough'
            props.strike = Uniword::Properties::Strike.new
          when 'subscript'
            va = Uniword::Properties::VerticalAlign.new
            va.value = 'subscript'
            props.vertical_align = va
          when 'superscript'
            va = Uniword::Properties::VerticalAlign.new
            va.value = 'superscript'
            props.vertical_align = va
          when 'monospace'
            props.fonts = Uniword::Wordprocessingml::RFonts.new(ascii: 'Courier New')
          when 'link'
            # Links need to be at the paragraph level (w:hyperlink)
            # Return the run; caller should wrap in Hyperlink
            return run
          when 'highlight'
            hl = Uniword::Properties::Highlight.new
            hl.value = 'yellow'
            props.highlight = hl
          when 'xref'
            return run
          when 'stem'
            return run
          else
            return run
          end

          run.properties = props unless plain_properties?(props)
          run
        end

        def build_ooxml_list(list_block)
          items = list_block.items || []
          items.map do |item|
            para = Uniword::Wordprocessingml::Paragraph.new
            para.properties = Uniword::Wordprocessingml::ParagraphProperties.new
            para.properties.num_id = 1
            para.properties.ilvl = (list_block.marker_level || 1) - 1

            content = item.flat_text
            run = Uniword::Wordprocessingml::Run.new
            run.text = Uniword::Wordprocessingml::Text.new(content: content)
            para.runs << run
            para
          end
        end

        def build_ooxml_table(table)
          tbl = Uniword::Wordprocessingml::Table.new

          table.rows.each do |row|
            tr = Uniword::Wordprocessingml::TableRow.new
            if row.header
              tr.properties = Uniword::Wordprocessingml::TableRowProperties.new(
                tbl_header: Uniword::Wordprocessingml::ValInt.new(value: 1)
              )
            end
            row.cells.each do |cell|
              tc = Uniword::Wordprocessingml::TableCell.new

              if nested_cell_blocks?(cell)
                append_cell_blocks(tc, cell.children)
              else
                para = Uniword::Wordprocessingml::Paragraph.new
                run = Uniword::Wordprocessingml::Run.new
                run.text = Uniword::Wordprocessingml::Text.new(content: cell.flat_text)
                para.runs << run
                tc.paragraphs << para
              end

              tc.column_span = cell.colspan if cell.colspan && cell.colspan > 1
              tc.row_span = cell.rowspan if cell.rowspan && cell.rowspan > 1

              tr.cells << tc
            end
            tbl.rows << tr
          end

          tbl
        end

        def nested_cell_blocks?(cell)
          Array(cell.children).any? do |child|
            child.is_a?(Ceradoc::CoreModel::StructuralElement) ||
              child.is_a?(Ceradoc::CoreModel::Block) ||
              child.is_a?(Ceradoc::CoreModel::ListBlock) ||
              child.is_a?(Ceradoc::CoreModel::Table) ||
              child.is_a?(Ceradoc::CoreModel::Image)
          end
        end

        def append_cell_blocks(cell, children)
          Array(children).each do |child|
            case child
            when Ceradoc::CoreModel::ListBlock
              build_ooxml_list(child).each { |para| cell.paragraphs << para }
            when Ceradoc::CoreModel::Table
              cell.tables << build_ooxml_table(child)
            when Ceradoc::CoreModel::Image
              cell.paragraphs << build_ooxml_image(child)
            when Ceradoc::CoreModel::StructuralElement
              append_heading_paragraph(cell, child.title) if child.title
              append_cell_blocks(cell, child.children)
            when Ceradoc::CoreModel::Block
              cell.paragraphs << build_ooxml_paragraph(child)
            end
          end
        end

        def append_heading_paragraph(cell, title)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: title.to_s)
          para.runs << run
          cell.paragraphs << para
        end

        def append_cell_blocks_to_builder(cell_builder, children)
          Array(children).each do |child|
            case child
            when Ceradoc::CoreModel::ListBlock
              build_ooxml_list(child).each { |para| cell_builder << para }
            when Ceradoc::CoreModel::Table
              cell_builder << build_ooxml_table(child)
            when Ceradoc::CoreModel::Image
              cell_builder << build_ooxml_image(child)
            when Ceradoc::CoreModel::StructuralElement
              cell_builder << build_heading(child.title, level: child.heading_level) if child.title
              append_cell_blocks_to_builder(cell_builder, child.children)
            when Ceradoc::CoreModel::Block
              cell_builder << build_ooxml_paragraph(child)
            end
          end
        end

        def build_ooxml_image(image)
          if image.src && File.exist?(image.src)
            run = Uniword::Builder::ImageBuilder.create_run(
              nil, image.src, alt_text: image.alt
            )
            para = Uniword::Wordprocessingml::Paragraph.new
          else
            para = Uniword::Wordprocessingml::Paragraph.new
            run = Uniword::Wordprocessingml::Run.new
            run.text = Uniword::Wordprocessingml::Text.new(
              content: "[Image: #{image.alt || image.src}]"
            )
          end
          para.runs << run
          para
        end

        def build_page_break
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.break = Uniword::Wordprocessingml::Break.new(type: 'page')
          para.runs << run
          para
        end

        def build_inline_text(inline)
          text = inline.content.to_s

          # resolve_format_type covers typed subclasses (BoldElement etc.)
          # that carry no explicit format_type attribute
          case inline.resolve_format_type
          when 'bold'    then Uniword::Builder.text(text, bold: true)
          when 'italic'  then Uniword::Builder.text(text, italic: true)
          when 'underline' then Uniword::Builder.text(text, underline: true)
          when 'strikethrough' then Uniword::Builder.text(text, strike: true)
          when 'highlight' then Uniword::Builder.text(text, highlight: 'yellow')
          when 'monospace' then Uniword::Builder.text(text, font: 'Courier New')
          when 'subscript', 'superscript'
            run = Uniword::Wordprocessingml::Run.new(text: text)
            props = Uniword::Wordprocessingml::RunProperties.new
            va = Uniword::Properties::VerticalAlign.new
            va.value = inline.resolve_format_type
            props.vertical_align = va
            run.properties = props
            run
          when 'link'
            Uniword::Builder.hyperlink(inline.target.to_s, text)
          else
            text
          end
        end

        def plain_properties?(props)
          props.bold.nil? &&
            props.italic.nil? &&
            props.underline.nil? &&
            props.strike.nil? &&
            props.vertical_align.nil? &&
            props.highlight.nil?
        end

        # Build OOXML footnote reference (w:footnoteReference)
        def build_ooxml_footnote_reference(footnote_ref)
          ref = Uniword::Wordprocessingml::FootnoteReference.new
          ref.id = footnote_ref.id.to_s

          run = Uniword::Wordprocessingml::Run.new
          run.footnote_reference = ref
          run
        end

        # Write CoreModel::Footnote definitions as a w:footnotes part on
        # the DocumentRoot. Reference runs carry the core ids verbatim,
        # keeping w:footnoteReference/@w:id aligned with w:footnote/@w:id.
        def attach_footnotes(footnotes, builder)
          return if Array(footnotes).empty?

          part = Uniword::Wordprocessingml::Footnotes.new
          footnotes.each do |fn|
            entry = Uniword::Wordprocessingml::Footnote.new(id: fn.id.to_s)
            entry.paragraphs << footnote_content_paragraph(fn)
            part.footnote_entries << entry
          end
          builder.model.footnotes = part
        end

        def footnote_content_paragraph(footnote)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: footnote.content.to_s)
          para.runs << run
          para
        end

        # Build OOXML footnote content as a paragraph placeholder
        def build_ooxml_footnote(footnote)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: footnote.content.to_s)
          para.runs << run
          para
        end

        # Build OOXML definition list as a two-column table
        def build_ooxml_definition_list(definition_list)
          tbl = Uniword::Wordprocessingml::Table.new

          Array(definition_list.items).each do |item|
            row = Uniword::Wordprocessingml::TableRow.new

            term_cell = Uniword::Wordprocessingml::TableCell.new
            term_para = Uniword::Wordprocessingml::Paragraph.new
            term_run = Uniword::Wordprocessingml::Run.new
            term_run.text = Uniword::Wordprocessingml::Text.new(content: item.term.to_s)
            term_props = Uniword::Wordprocessingml::RunProperties.new
            term_props.bold = Uniword::Properties::Bold.new
            term_run.properties = term_props
            term_para.runs << term_run
            term_cell.paragraphs << term_para

            def_cell = Uniword::Wordprocessingml::TableCell.new
            def_text = Array(item.definitions).map(&:to_s).join('; ')
            def_para = Uniword::Wordprocessingml::Paragraph.new
            def_run = Uniword::Wordprocessingml::Run.new
            def_run.text = Uniword::Wordprocessingml::Text.new(content: def_text)
            def_para.runs << def_run
            def_cell.paragraphs << def_para

            row.cells << term_cell
            row.cells << def_cell
            tbl.rows << row
          end

          tbl
        end

        # Build OOXML TOC as a text placeholder
        def build_ooxml_toc(_toc)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: '[Table of Contents]')
          para.runs << run
          para
        end

        # Build OOXML term as a bold paragraph
        def build_ooxml_term(term)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: term.text.to_s)
          run_props = Uniword::Wordprocessingml::RunProperties.new
          run_props.bold = Uniword::Properties::Bold.new
          run.properties = run_props
          para.runs << run
          para
        end

        def build_ooxml_abbreviation(abbr)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          text = abbr.term.to_s
          text += " (#{abbr.definition})" if abbr.definition
          run.text = Uniword::Wordprocessingml::Text.new(content: text)
          para.runs << run
          para
        end

        def build_ooxml_bibliography(bib)
          entries = Array(bib.entries).map { |e| build_ooxml_bibliography_entry(e) }

          result = []
          result << build_heading(bib.title, level: bib.level || 2) if bib.title
          result.concat(entries)
          result
        end

        def build_ooxml_bibliography_entry(entry)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: entry.display_text)
          para.runs << run
          para
        end

        def build_ooxml_toc_entry(entry)
          para = Uniword::Wordprocessingml::Paragraph.new
          run = Uniword::Wordprocessingml::Run.new
          run.text = Uniword::Wordprocessingml::Text.new(content: entry.title.to_s)
          para.runs << run
          para
        end

        # The correspondence-declared hooks (#387) are the dispatch
        # surface: the table names them, so they stay public to the
        # dispatcher.
        public :transform_structural_element, :transform_annotation_block,
               :transform_block, :transform_list, :transform_table,
               :transform_image, :transform_inline,
               :build_ooxml_footnote_reference, :build_ooxml_footnote,
               :build_ooxml_definition_list, :build_ooxml_toc,
               :build_ooxml_term, :build_ooxml_abbreviation,
               :build_ooxml_bibliography, :build_ooxml_bibliography_entry,
               :build_ooxml_toc_entry
      end
    end
  end
end
