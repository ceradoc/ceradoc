# frozen_string_literal: true

module Ceradoc
  module Rst
    # Builds the typed table models from the raw table lines the grammar
    # captures. Both reStructuredText flavours are recognized structurally
    # by the grammar; the cell geometry is worked out here.
    class TableBuilder
      # @param style [Symbol] :grid or :simple
      # @param lines [Array<String>] raw table lines, borders included
      # @param parser [Ceradoc::Rst::Parser] supplies inline parsing
      def initialize(style, lines, parser)
        @style = style
        @lines = Array(lines).map(&:chomp)
        @parser = parser
      end

      # @return [Ceradoc::Rst::Model::GridTable, Ceradoc::Rst::Model::SimpleTable]
      def build
        rows, header_rows = @style == :grid ? build_grid : build_simple
        klass = @style == :grid ? Model::GridTable : Model::SimpleTable
        klass.new(rows: rows, header_rows: header_rows)
      end

      private

      # ---- grid tables (`+---+` borders, `|`-delimited cells) ----

      def build_grid
        columns = plus_positions(@lines.first.to_s)
        return [[], 0] if columns.empty?

        rows = []
        current = []
        header_rows = 0
        @lines.each do |line|
          if border?(line)
            rows << grid_row(current, columns) unless current.empty?
            current = []
            header_rows = rows.length if line.include?('=')
          elsif line.start_with?('|', '+')
            current << line
          end
        end
        rows << grid_row(current, columns) unless current.empty?
        [rows, header_rows]
      end

      # A cell spans a column when no line of the row marks that column
      # boundary with `|`.
      def grid_row(lines, columns)
        cells = []
        index = 0
        while index < columns.length - 1
          span = 1
          span += 1 while index + span < columns.length - 1 &&
                          lines.none? { |line| line[columns[index + span]] == '|' }

          left = columns[index]
          right = columns[index + span]
          text = lines.map { |line| slice(line, left + 1, right) }.join("\n").strip
          cells << cell(text, colspan: span)
          index += span
        end
        Model::TableRow.new(cells: cells)
      end

      def plus_positions(line)
        line.each_char.with_index.filter_map { |char, index| index if char == '+' }
      end

      def slice(line, from, to)
        line[from...to].to_s.ljust(to - from)
      end

      def border?(line)
        line.start_with?('+') && line.match?(/\A[+=\-]+\z/)
      end

      # ---- simple tables (`====  ====` column-run borders) ----

      # A header split exists only when a third border follows body content;
      # two borders mean the table has no header.
      def build_simple
        borders = @lines.each_index.select { |index| simple_border?(@lines[index]) }
        return [[], 0] if borders.empty?

        ranges = column_ranges(@lines[borders.first])
        rows = @lines.reject { |line| simple_border?(line) }.map { |line| simple_row(line, ranges) }
        header_rows = borders.length >= 3 ? rows.length - (@lines.length - borders.length - 1) : 0
        [rows, header_rows]
      end

      def simple_row(line, ranges)
        cells = ranges.map do |from, to|
          text = to.nil? ? line[from..].to_s : line[from...to].to_s
          cell(text.strip)
        end
        Model::TableRow.new(cells: cells)
      end

      # The `=` runs of a border line. The last run is unbounded: docutils
      # lets the rightmost simple-table column run to the line end.
      def column_ranges(line)
        ranges = []
        line.scan(/=+/) { ranges << [Regexp.last_match.begin(0), Regexp.last_match.end(0)] }
        ranges.last[1] = nil unless ranges.empty?
        ranges
      end

      def simple_border?(line)
        line.match?(/\A=+(\s+=+)+\s*\z/)
      end

      def cell(text, colspan: 1)
        Model::TableCell.new(
          text: text,
          children: @parser.parse_inline(text),
          colspan: colspan
        )
      end
    end
  end
end
