# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # Base of the two reStructuredText table flavours. `header_rows`
      # counts the leading rows that are a header.
      class Table < Base
        attribute :rows, TableRow, collection: true, default: []
        attribute :header_rows, :integer, default: -> { 0 }

        key_value do
          map 'rows', to: :rows
          map 'header_rows', to: :header_rows, render_default: true
        end
      end
    end
  end
end
