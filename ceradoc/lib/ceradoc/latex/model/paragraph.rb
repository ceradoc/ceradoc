# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # A prose paragraph: inline content only. Its plain-text rendering is
      # derived at the CoreModel boundary, so the model never carries a
      # second, possibly disagreeing copy of the text.
      class Paragraph < Block
        attribute :inlines, Inline, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
