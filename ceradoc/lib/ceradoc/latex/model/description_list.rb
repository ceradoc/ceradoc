# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `description` environment: each `\item[Term]` carries its own term
      # label and definition blocks.
      class DescriptionList < Block
        attribute :items, ListItem, collection: true, default: -> { [] }
      end
    end
  end
end
