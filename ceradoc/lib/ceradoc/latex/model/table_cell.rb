# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # One cell of a `tabular` row: inline content.
      class TableCell < Base
        attribute :inlines, Inline, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
