# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `assert <expression>` — an executable conformance statement. The
      # implementation evaluates the expression and reports a failed
      # assertion naming it.
      class AssertStatement < Base
        attribute :expression, Expression, polymorphic_class: true
        attribute :source, :string
      end
    end
  end
end
