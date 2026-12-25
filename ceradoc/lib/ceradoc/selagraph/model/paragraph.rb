# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A run of prose lines. +lines+ keeps the source line breaks;
      # +inlines+ is the parsed inline content of the joined text.
      class Paragraph < Base
        attribute :lines, :string, collection: true
        attribute :inlines, Base, collection: true, polymorphic_class: true

        def text
          Array(lines).join("\n")
        end
      end
    end
  end
end
