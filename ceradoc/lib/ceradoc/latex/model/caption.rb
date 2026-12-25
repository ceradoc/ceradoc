# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `\caption{…}` — inline content, so formatting inside a caption
      # survives the round-trip.
      class Caption < Base
        attribute :inlines, Inline, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
