# frozen_string_literal: true

module Ceradoc
  module Latex
    # LaTeX lint rules (#671). Each rule checks the LaTeX model tree — never
    # the source text. RULES is a declaration a Context's lint registry picks
    # up; adding a rule is adding one file under lint/ plus its autoload here.
    #
    # Severities are declared per rule as SEVERITY and restated in
    # docs/_references/formatting-linting.adoc. A policy layer may override
    # them (Lint::Policy.resolve) — the value here is the default.
    module Lint
      autoload :UndefinedReferences, "#{__dir__}/lint/undefined_references"
      autoload :CitationKeys, "#{__dir__}/lint/citation_keys"
      autoload :FloatPlacement, "#{__dir__}/lint/float_placement"

      RULES = [UndefinedReferences, CitationKeys, FloatPlacement].freeze
    end
  end
end
