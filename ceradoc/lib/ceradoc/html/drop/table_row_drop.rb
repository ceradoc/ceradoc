# frozen_string_literal: true

module Ceradoc
  module Html
    module Drop
      class TableRowDrop < Base
        def header?
          @model.header == true
        end

        def html_tag
          'tr'
        end

        def cells
          children_to_liquid(@model.cells)
        end
      end

      TableRowDrop.for_model CoreModel::TableRow
    end
  end
end
