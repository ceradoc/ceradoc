# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Markdown lint rules (#165 follow-up): model-driven checks over
    # the Markdown model tree. Rules self-register into
    # Ceradoc::Lint.registry when this file is loaded.
    module Lint
      autoload :Registrations, "#{__dir__}/lint/registrations"

      RULES = Registrations::RULES

      RULES.each { |rule| Ceradoc::Lint.registry.register(rule) }
    end
  end
end
