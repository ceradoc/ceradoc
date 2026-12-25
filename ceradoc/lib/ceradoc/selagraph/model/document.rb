# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # The root of a Selagraph document: the interpreter line, then a flat
      # sequence of top-level constructs. Sections nest their own children,
      # so the tree is two levels deep at the root by design.
      class Document < Base
        attribute :shebang, Shebang
        attribute :blocks, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
