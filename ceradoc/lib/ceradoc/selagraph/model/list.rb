# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A bullet (`*`) or ordered (`.`) list.
      class List < Base
        attribute :ordered, :boolean, default: false
        attribute :items, ListItem, collection: true
      end
    end
  end
end
