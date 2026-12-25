# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `itemize` (and `description`) environment.
      class UnorderedList < Block
        attribute :items, ListItem, collection: true, default: -> { [] }
      end
    end
  end
end
