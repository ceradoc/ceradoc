# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # An explicit-markup comment (`.. text` that is no other construct).
      class Comment < Base
        attribute :text, :string
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'text', to: :text
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
