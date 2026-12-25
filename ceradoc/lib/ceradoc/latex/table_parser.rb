# frozen_string_literal: true

module Ceradoc
  module Latex
    # `tabular` capture → typed table. The grammar owns the grid structure
    # (rows, cells, rules, column specification); this module assembles the
    # model.
    module TableParser
      private

      def build_table(payload)
        rows = each_capture(payload[:rows]).filter_map do |label, row|
          next unless label == :cells

          Model::TableRow.new(cells: each_capture(row).filter_map do |cell_label, cell|
            next unless cell_label == :cell

            Model::TableCell.new(inlines: strip_inline_padding(build_inlines(cell)))
          end)
        end
        Model::Table.new(columns: column_spec(payload), rows: rows)
      end

      # `\begin{tabular}{|ll|}`: the specification is the group's source text.
      def column_spec(payload)
        columns = payload[:columns]
        return nil unless columns

        each_capture(columns[:content]).filter_map { |label, text| text.to_s if label == :text }.join
      end
    end
  end
end
