# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One PSV table row.
      class TableRow < Base
        attribute :cells, TableCell, collection: true
      end
    end
  end
end
