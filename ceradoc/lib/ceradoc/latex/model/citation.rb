# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # \cite{…} / \citep{…} / \citet{…} — a bibliographic citation.
      # +target+ is the comma-separated key list as the source spells it;
      # the optional argument (`\cite[p.~3]{key}`) is the +locator+ that
      # narrows the cited entry.
      class Citation < Inline
        attribute :target, :string
        attribute :locator, :string
      end
    end
  end
end
