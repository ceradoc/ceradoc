# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # One step of a path: a name plus the `[ … ]` predicates attached to it.
      class PathStep < Base
        attribute :name, :string
        attribute :predicates, Expression, collection: true, polymorphic_class: true
      end
    end
  end
end
