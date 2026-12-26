# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Selagraph lint rules (#671). Each rule checks the Selagraph model tree
    # — never the source text. RULES is a declaration a Context's lint
    # registry picks up; adding a rule is adding one file under lint/ plus
    # its autoload here.
    #
    # The semantic vocabulary a document works against is the one its own
    # `module` blocks declare ({Ceradoc::Selagraph::Vocabulary}). A module a
    # document only `use`s is opaque to the linter — it may be authored in
    # another file — so no rule guesses at its contents.
    #
    # Severities are declared per rule as SEVERITY and restated in
    # docs/_references/formatting-linting.adoc. A policy layer may override
    # them (Lint::Policy.resolve) — the value here is the default.
    module Lint
      autoload :BlockTypes, "#{__dir__}/lint/block_types"
      autoload :SlotCardinality, "#{__dir__}/lint/slot_cardinality"
      autoload :Interpolations, "#{__dir__}/lint/interpolations"

      RULES = [BlockTypes, SlotCardinality, Interpolations].freeze
    end
  end
end
