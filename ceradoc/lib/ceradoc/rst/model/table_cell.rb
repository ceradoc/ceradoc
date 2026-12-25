# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One table cell: inline content plus optional spans.
      class TableCell < Base
        attribute :text, :string
        attribute :children, Base, collection: true, default: []
        attribute :rowspan, :integer, default: -> { 1 }
        attribute :colspan, :integer, default: -> { 1 }

        key_value do
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'rowspan', to: :rowspan, render_default: true
          map 'colspan', to: :colspan, render_default: true
        end
      end
    end
  end
end
