# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A block quote: an indented block relative to its parent.
      class BlockQuote < Base
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
