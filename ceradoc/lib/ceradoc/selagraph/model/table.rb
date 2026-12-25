# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # An AsciiDoc PSV table: `|===` … `|===`, cells separated by `|`.
      class Table < Base
        attribute :rows, TableRow, collection: true

        def header_row
          Array(rows).first
        end
      end
    end
  end
end
