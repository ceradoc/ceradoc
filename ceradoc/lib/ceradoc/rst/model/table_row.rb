# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One table row.
      class TableRow < Base
        attribute :cells, TableCell, collection: true, default: []
        attribute :header, :boolean, default: -> { false }

        key_value do
          map 'cells', to: :cells
          map 'header', to: :header, render_default: true
        end
      end
    end
  end
end
