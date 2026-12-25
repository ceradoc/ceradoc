# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # \cite{…} / \citep{…} / \citet{…} — a bibliographic citation key.
      class Citation < Inline
        attribute :target, :string
      end
    end
  end
end
