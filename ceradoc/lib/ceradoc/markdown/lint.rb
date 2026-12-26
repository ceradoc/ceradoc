# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Markdown lint rules (#165 follow-up, extended by #671): model-driven
    # checks over the Markdown model tree. RULES is a declaration; a
    # Context's lint registry picks it up for every registered Markdown
    # format.
    #
    # NOTE: two of the classic markdownlint complaints are structurally
    # unobservable here, and neither is faked with a text scan — the parser
    # canonicalizes list indentation into nested {List} nodes (MD007's
    # subject), and it does not model link reference DEFINITIONS at all, so
    # `[text][ref]` arrives as literal text (MD051's subject). Both gaps are
    # recorded in docs/_references/limitations.adoc.
    #
    # Severities are declared per rule as SEVERITY and restated in
    # docs/_references/formatting-linting.adoc. A policy layer may override
    # them (Lint::Policy.resolve) — the value here is the default.
    module Lint
      autoload :Registrations, "#{__dir__}/lint/registrations"
      autoload :DocumentTitle, "#{__dir__}/lint/document_title"
      autoload :CodeLanguage, "#{__dir__}/lint/code_language"

      RULES = [*Registrations::RULES, DocumentTitle, CodeLanguage].freeze
    end
  end
end
