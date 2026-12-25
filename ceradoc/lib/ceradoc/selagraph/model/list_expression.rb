# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `[a, b]` — a list literal: the way an expression names a list
      # directly (`join([s.title, s.type], ":")`).
      class ListExpression < Expression
        attribute :items, Expression, collection: true, polymorphic_class: true
      end
    end
  end
end
