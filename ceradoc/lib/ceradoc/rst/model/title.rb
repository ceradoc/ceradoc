# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # The document title: a promoted top-level section title
      # (`Title` / `=====`), the docutils "document title" transform.
      class Title < Base
        attribute :text, :string
        # Typed inline children of the title line.
        attribute :children, Base, collection: true, default: []
        # The underline adornment character the source used.
        attribute :adornment, :string

        key_value do
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'adornment', to: :adornment
        end
      end
    end
  end
end
