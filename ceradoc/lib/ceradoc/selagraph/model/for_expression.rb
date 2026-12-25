# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `for s in <source> [where <predicate>] { <body> }` — a comprehension.
      # The source is a list (or a single node, taken as a one-item list);
      # `where` filters the items; the body is evaluated once per surviving
      # item with the variable bound and the item as `this`.
      class ForExpression < Expression
        attribute :variable, :string
        attribute :source, Expression, polymorphic_class: true
        attribute :where, Expression, polymorphic_class: true
        attribute :body, Expression, collection: true, polymorphic_class: true
      end
    end
  end
end
