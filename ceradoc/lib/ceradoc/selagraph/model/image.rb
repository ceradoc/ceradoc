# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `image::target[attributes]` — a block image. +attributes+ keeps the
      # bracketed attribute list verbatim.
      class Image < Base
        attribute :target, :string
        attribute :attributes, :string

        # The first positional attribute of the bracketed list, if any.
        def alt
          list = attributes.to_s
          list.empty? ? nil : list[/\A[^,\]]*/].to_s
        end
      end
    end
  end
end
