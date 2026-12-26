# frozen_string_literal: true

module Ceradoc
  module Rst
    # reStructuredText lint rules (#671). Each rule checks the RST model tree
    # — never the source text. RULES is a declaration a Context's lint
    # registry picks up; adding a rule is adding one file under lint/ plus
    # its autoload here.
    #
    # NOTE: two of the classic docutils complaints are structurally
    # unobservable here, and neither is faked with a text scan — the parser
    # assigns every section its level from the order its adornment style
    # first appears (so a level can never skip), and the canonical serializer
    # re-derives every title underline from the title it sits under (so a
    # short underline is `ceradoc fmt`'s fix, not a finding).
    #
    # Severities are declared per rule as SEVERITY and restated in
    # docs/_references/formatting-linting.adoc. A policy layer may override
    # them (Lint::Policy.resolve) — the value here is the default.
    module Lint
      autoload :DirectiveTable, "#{__dir__}/lint/directive_table"
      autoload :DirectiveArguments, "#{__dir__}/lint/directive_arguments"
      autoload :DirectiveOptions, "#{__dir__}/lint/directive_options"
      autoload :TitleAdornment, "#{__dir__}/lint/title_adornment"
      autoload :Substitutions, "#{__dir__}/lint/substitutions"

      RULES = [DirectiveArguments, DirectiveOptions, TitleAdornment, Substitutions].freeze
    end
  end
end
