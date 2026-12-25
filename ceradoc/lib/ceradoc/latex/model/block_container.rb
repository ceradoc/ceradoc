# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # A block that holds nested blocks (quotes, list items, floats,
      # alignment environments). `blocks` is heterogeneous, so it carries
      # the polymorphic-class marker the serialization registry dispatches
      # on (same contract as CoreModel's `children`).
      class BlockContainer < Block
        attribute :blocks, Block, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
