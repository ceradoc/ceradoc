# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One list item: the marker, its first line, and its continuation
      # lines.
      class ListItem < Base
        attribute :marker, :string
        attribute :lines, :string, collection: true
        attribute :inlines, Base, collection: true, polymorphic_class: true

        def text
          Array(lines).join("\n")
        end
      end
    end
  end
end
