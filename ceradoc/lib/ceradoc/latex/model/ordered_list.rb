# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `enumerate` environment.
      class OrderedList < Block
        attribute :items, ListItem, collection: true, default: -> { [] }
      end
    end
  end
end
