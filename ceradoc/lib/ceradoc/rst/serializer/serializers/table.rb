# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      module Serializers
        # Shared column geometry of the two table flavours.
        module TableGeometry
          private

          def column_count(rows)
            rows.map { |row| Array(row.cells).length }.max || 0
          end

          def column_widths(rows, minimum)
            Array.new(column_count(rows), minimum).tap do |widths|
              rows.each do |row|
                Array(row.cells).each_with_index do |cell, index|
                  widths[index] = [widths[index], cell.text.to_s.length].max
                end
              end
            end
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
            cells = Array(row.cells).each_with_index.map do |cell, index|
              "#{BAR} #{cell.text.to_s.ljust(widths[index])} "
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
