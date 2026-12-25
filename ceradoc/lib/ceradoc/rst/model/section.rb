# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A section: a title line underlined (and optionally overlined) with
      # one repeated adornment character. `level` is the docutils
      # document-wide hierarchy level (1 = outermost).
      class Section < Base
        attribute :level, :integer, default: -> { 1 }
        attribute :title, :string
        attribute :children, Base, collection: true, default: []
        attribute :blocks, Base, collection: true, default: []
        # Adornment character and whether the source used an overline too;
        # carried so serialization reproduces the source spelling.
        attribute :adornment, :string
        attribute :overline, :boolean, default: -> { false }

        key_value do
          map 'level', to: :level, render_default: true
          map 'title', to: :title
          map 'children', to: :children, polymorphic: POLYMORPHIC
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
          map 'adornment', to: :adornment
          map 'overline', to: :overline, render_default: true
        end
      end
    end
  end
end
