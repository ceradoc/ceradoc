# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `tabular` / `tabular*` / `longtable`. `columns` is the literal
      # column specification (`ll`, `|r|c|`); `content` keeps the source
      # body so a table whose grid could not be read still round-trips.
      class Table < Block
        attribute :columns, :string
        attribute :rows, TableRow, collection: true, default: -> { [] }
        attribute :content, :string
      end
    end
  end
end
