# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A literal: a string, an integer, a boolean or nil. `literal_type` is
      # one of `string`, `integer`, `boolean`, `nil`.
      class LiteralExpression < Expression
        attribute :value, :string
        attribute :literal_type, :string
      end
    end
  end
end
