# frozen_string_literal: true

module Ceradoc
  module Docx
    module Transform
      module Rules
        # Transforms w:tbl (Table) elements to CoreModel::Table.
        #
        # Walks the OOXML table structure (Table → TableRow → TableCell)
        # and produces the corresponding CoreModel tree.
        #
        # Cell paragraphs are transformed through the rule system to preserve
        # inline formatting (bold, italic, links) as InlineElement objects.
        # Print-layout properties (frame, grid, width) are NOT mapped — CoreModel
        # is a semantic model, not a print layout language.
        class TableRule < Rule
          include OrderedContent

          def matches?(element)
            defined?(Uniword::Wordprocessingml::Table) &&
              element.is_a?(Uniword::Wordprocessingml::Table)
          end

          def apply(table, context)
            @spans = cell_spans(table.rows)
            CoreModel::Table.new(
              rows: table.rows.each_with_index
                .map { |row, r| transform_row(row, r, context) }
            )
          end

          private

          def transform_row(row, row_index, context)
            cells = row.cells.each_with_index.filter_map do |cell, cell_index|
              spec = @spans[[row_index, cell_index]]
              # a vMerge continuation is covered: the cell above
              # already spans into this row
              next if spec[:covered]

              transform_cell(cell, spec, context)
            end
            CoreModel::TableRow.new(cells: cells, header: row_header?(row))
          end

          # The grid geometry of every cell: colspan from w:gridSpan,
          # rowspan grown over the w:vMerge continuations below a
          # restart cell, and a covered flag for the continuations
          # themselves. Uniword's TableCell#column_span/#row_span are
          # builder conveniences the parser never fills; the document
          # carries the spans in the cell properties.
          def cell_spans(rows)
            specs = {}
            rows.each_with_index do |row, r|
              row.cells.each_with_index do |cell, ci|
                colspan = cell.properties&.grid_span&.value.to_i
                colspan = 1 if colspan < 1
                v_merge = cell.properties&.v_merge
                specs[[r, ci]] = {
                  colspan: colspan, rowspan: 1,
                  covered: !v_merge.nil? && v_merge.value.to_s != 'restart'
                }
              end
            end
            specs.each do |(r, ci), spec|
              next if spec[:covered]

              column = column_of(specs, r, ci)
              (r + 1...rows.size).each do |below|
                covering = cell_covering(specs, rows, below, column)
                break unless covering && specs[[below, covering]][:covered]

                spec[:rowspan] += 1
              end
            end
            specs
          end

          # The grid column the cell at (row, index) starts at.
          def column_of(specs, row_index, cell_index)
            (0...cell_index).sum do |ci|
              specs[[row_index, ci]][:colspan]
            end
          end

          # Every paragraph of the cell contributes its inline children;
          # a hard line break precedes each paragraph after the first,
          # so caption cells keep their paragraph boundaries.
          def cell_paragraph_inlines(cell, context)
            children = []
            cell_paragraphs(cell).each do |para|
              children << CoreModel::InlineElement.new(format_type: 'hard_line_break')
              children.concat(extract_inline_from_paragraph(para, context))
            end
            children.drop(1)
          end

          # The cell index in `row` whose colspan range covers `column`.
          def cell_covering(specs, rows, row_index, column)
            cursor = 0
            rows[row_index].cells.each_index.find do |ci|
              span = specs[[row_index, ci]][:colspan]
              covers = cursor <= column && column < cursor + span
              cursor += span
              covers
            end
          end

          # The persisted header flag lives in w:trPr/w:tblHeader
          # (row.properties.tbl_header); TableRow#header? is a runtime-only
          # accessor that deserialized documents never populate.
          def row_header?(row)
            tbl_header = row.properties&.tbl_header
            return row.header? unless tbl_header.is_a?(Uniword::Wordprocessingml::ValInt)

            # <w:tblHeader/> without w:val means "on" (ST_OnOff semantics)
            return true if tbl_header.value.nil?

            tbl_header.value.to_i.positive?
          end

          def transform_cell(cell, span, context)
            # Paragraph boundaries inside a cell survive as hard line
            # breaks: a caption cell carrying several paragraphs ("Tn 31
            # – Tn 47 …" / "Bezugsort …") must not flatten into one run.
            inline_children = cell_paragraph_inlines(cell, context)

            props = cell.properties

            CoreModel::TableCell.new(
              content: extract_plain_text(inline_children),
              alignment: props&.vertical_align&.to_s,
              colspan: span[:colspan],
              rowspan: span[:rowspan],
              header: header_cell?(cell),
              children: inline_children
            )
          end

          # Transform a cell paragraph and extract its inline children
          def extract_inline_from_paragraph(para, context)
            transformed = context.transform(para)
            return [] unless transformed

            # If it's a Block with children (inline elements), extract them
            if transformed.is_a?(CoreModel::Block) && transformed.children.any?
              transformed.children
            elsif transformed.is_a?(CoreModel::Block)
              [transformed.content].compact
            else
              [transformed]
            end
          end

          def cell_paragraphs(cell)
            cell.paragraphs || []
          end

          def header_cell?(cell)
            return false unless cell.properties

            vm = cell.properties.v_merge
            vm&.value.to_s == 'restart'
          end
        end
      end
    end
  end
end
