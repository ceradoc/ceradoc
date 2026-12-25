# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `not <operand>` — a unary expression.
      class UnaryExpression < Expression
        attribute :operator, :string
        attribute :operand, Expression, polymorphic_class: true
      end
    end
  end
end
