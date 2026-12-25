# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Inline (paragraph-level) LaTeX element. Abstract: every concrete
      # inline inherits from it, so `inlines` collections are typed `Inline`
      # and dispatch on the class.
      class Inline < Base; end
    end
  end
end
