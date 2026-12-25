# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A paragraph: one or more unindented lines.
      class Paragraph < Base
        attribute :text, :string
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
