# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # One row of a `tabular` body.
      class TableRow < Base
        attribute :cells, TableCell, collection: true, default: -> { [] }
      end
    end
  end
end
