# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `count(sections)`, `entry(s.title, s.id)`, `model.describe("…")` — a
      # call. `name` is the callee, dotted for the built-in namespaces
      # (`model.describe`).
      class CallExpression < Expression
        attribute :name, :string
        attribute :arguments, Expression, collection: true, polymorphic_class: true
      end
    end
  end
end
