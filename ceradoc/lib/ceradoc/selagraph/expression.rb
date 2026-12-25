# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The expression language of interpretive Selagraph. The AST lives in
    # {Model} as ordinary typed model classes (`LiteralExpression`,
    # `PathExpression`, `BinaryExpression`, `CallExpression`,
    # `ForExpression`, …); this namespace owns the two text directions:
    # {Parser} (text -> AST) and {Display} (AST -> canonical text).
    module Expression
      class ParseError < Ceradoc::Selagraph::Error; end

      autoload :Display, "#{__dir__}/expression/display"
      autoload :Evaluator, "#{__dir__}/expression/evaluator"
      autoload :Parser, "#{__dir__}/expression/parser"
    end
  end
end
