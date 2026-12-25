# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # \ref{…} / \eqref{…} / \autoref{…} — a cross-reference to a label.
      class CrossReference < Inline
        attribute :target, :string
      end
    end
  end
end
