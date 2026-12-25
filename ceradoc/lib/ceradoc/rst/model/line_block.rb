# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A line block (`|` lines): preserves explicit line breaks.
      class LineBlock < Base
        attribute :lines, LineBlockLine, collection: true, default: []

        key_value do
          map 'lines', to: :lines
        end
      end
    end
  end
end
