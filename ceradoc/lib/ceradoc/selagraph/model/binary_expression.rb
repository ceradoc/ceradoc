# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `left <operator> right` — `~=` (glob match), `==`, `!=`, `>`, `<`,
      # `>=`, `<=`, `and`, `or`.
      class BinaryExpression < Expression
        attribute :operator, :string
        attribute :left, Expression, polymorphic_class: true
        attribute :right, Expression, polymorphic_class: true
      end
    end
  end
end
