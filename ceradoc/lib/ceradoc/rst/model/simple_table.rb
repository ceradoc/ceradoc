# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A simple table: `====  ====` column-run borders.
      class SimpleTable < Table
        key_value do
          map 'rows', to: :rows
          map 'header_rows', to: :header_rows, render_default: true
        end
      end
    end
  end
end
