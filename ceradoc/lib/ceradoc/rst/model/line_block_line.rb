# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # One line of a line block. `indent` carries the source indentation
      # step so nested line blocks round-trip.
      class LineBlockLine < Base
        attribute :indent, :integer, default: -> { 0 }
        attribute :text, :string
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'indent', to: :indent, render_default: true
          map 'text', to: :text
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
