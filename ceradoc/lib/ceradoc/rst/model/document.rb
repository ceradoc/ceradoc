# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # Root of the reStructuredText model: an optional promoted title
      # plus the top-level block sequence.
      class Document < Base
        attribute :title, Title
        attribute :blocks, Base, collection: true, default: []

        key_value do
          map 'title', to: :title
          map 'blocks', to: :blocks, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
