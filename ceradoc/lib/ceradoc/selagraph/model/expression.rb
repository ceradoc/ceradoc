# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # Abstract base of the expression AST. `{ … }` in an interpretive
      # document, a rule body and an `assert` are all expressions; the
      # concrete node classes below are the result algebra's syntax:
      # literals, paths, calls, comparisons and comprehensions.
      class Expression < Base
      end
    end
  end
end
