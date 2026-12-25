# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A footnote definition: `.. [1] body`.
      class Footnote < Base
        attribute :label, :string
        attribute :content, :string
        attribute :children, Base, collection: true, default: []
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'label', to: :label
          map 'content', to: :content
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
