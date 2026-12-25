# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `tabular` / `tabular*` / `longtable`. `columns` is the literal
      # column specification (`ll`, `|r|c|`). A `tabular` whose grid the
      # grammar cannot read is not a Table at all: it stays a
      # RawEnvironment, so its source survives verbatim.
      class Table < Block
        attribute :columns, :string
        attribute :rows, TableRow, collection: true, default: -> { [] }
      end
    end
  end
end
