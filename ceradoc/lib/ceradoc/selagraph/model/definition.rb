# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `term:: definition` — one definition-list entry.
      class Definition < Base
        attribute :term, :string
        attribute :definition, :string
        attribute :inlines, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
