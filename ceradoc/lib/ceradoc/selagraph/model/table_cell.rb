# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One PSV table cell. +format+ keeps the `.2+` / `4+^` / `5+a`
      # specifier verbatim (span, alignment, style).
      class TableCell < Base
        attribute :format, :string
        attribute :text, :string
        attribute :inlines, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
