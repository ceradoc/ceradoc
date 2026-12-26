# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Shared column geometry of the two table flavours.
        module TableGeometry
          private

          def colspan(cell)
            value = cell.colspan.to_i
            value.positive? ? value : 1
          end

          def column_count(rows)
            rows.map { |row| Array(row.cells).sum { |cell| colspan(cell) } }.max || 0
          end

          def column_widths(rows, minimum)
            Array.new(column_count(rows), minimum).tap do |widths|
              rows.each do |row|
                index = 0
                Array(row.cells).each do |cell|
                  remaining = widths.length - index
                  break if remaining <= 0

                  span = [colspan(cell), remaining].min
                  widen(widths, index, span, cell.text.to_s.length)
                  index += span
                end
              end
            end
          end

          # A spanning cell needs its whole covered column run to be wide
          # enough: merging two adjacent cells into one drops a `| ` + ` `
          # separator pair, i.e. 3 characters.
          def widen(widths, index, span, length)
            if span == 1
              widths[index] = [widths[index], length].max
            else
              available = widths[index, span].sum + (3 * (span - 1))
              deficit = length - available
              widths[index + span - 1] += deficit if deficit.positive?
            end
          end

          def span_width(widths, index, span)
            widths[index, span].sum + (3 * (span - 1))
          end

          # The border closing a header row is the header separator, but only
          # when the next row is body: consecutive header rows keep going.
          def closes_header?(rows, index)
            rows[index].header && !(rows[index + 1] && rows[index + 1].header)
          end
        end

        # Grid table: `+---+` borders, `|`-delimited cells.
        class GridTable < Base
          include TableGeometry

          CORNER = '+'
          DASH = '-'
          EQUAL = '='
          BAR = '|'
          MIN_WIDTH = 3

          def serialize(node)
            rows = Array(node.rows)
            return '' if rows.empty?

            widths = column_widths(rows, MIN_WIDTH)
            lines = [border(widths, DASH)]
            rows.each_with_index do |row, index|
              lines << row_line(row, widths)
              lines << border(widths, closes_header?(rows, index) ? EQUAL : DASH)
            end
            lines.join("\n")
          end

          private

          def border(widths, char)
            "#{widths.map { |width| CORNER + (char * (width + 2)) }.join}#{CORNER}"
          end

          def row_line(row, widths)
            cells = []
            index = 0
            Array(row.cells).each do |cell|
              break if index >= widths.length

              span = [colspan(cell), widths.length - index].min
              width = span_width(widths, index, span)
              cells << "#{BAR} #{cell.text.to_s.ljust(width)} "
              index += span
            end
            while index < widths.length
              cells << "#{BAR} #{''.ljust(widths[index])} "
              index += 1
            end
            "#{cells.join}#{BAR}"
          end
        end

        # Simple table: `====  ====` column-run borders.
        class SimpleTable < Base
          include TableGeometry

          EQUAL = '='
          MIN_WIDTH = 3

          def serialize(node)
            rows = Array(node.rows)
            return '' if rows.empty?

            widths = column_widths(rows, MIN_WIDTH)
            lines = [border(widths)]
            rows.each_with_index do |row, index|
              lines << row_line(row, widths)
              lines << border(widths) if closes_header?(rows, index)
            end
            lines << border(widths)
            lines.join("\n")
          end

          private

          def border(widths)
            widths.map { |width| EQUAL * width }.join('  ')
          end

          def row_line(row, widths)
            Array(row.cells).each_with_index.map do |cell, index|
              cell.text.to_s.ljust(widths[index])
            end.join('  ').rstrip
          end
        end
      end
    end
  end
end
