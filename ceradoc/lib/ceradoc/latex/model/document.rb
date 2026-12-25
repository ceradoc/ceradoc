# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # A LaTeX document: preamble metadata plus the body's blocks.
      class Document < Base
        attribute :metadata, Metadata
        attribute :blocks, Block, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
