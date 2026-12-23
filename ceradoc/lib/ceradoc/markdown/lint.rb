# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Markdown lint rules (#165 follow-up): model-driven checks over
    # the Markdown model tree. RULES is a declaration; a Context's lint
    # registry picks it up for every registered Markdown format.
    module Lint
      autoload :Registrations, "#{__dir__}/lint/registrations"

      RULES = Registrations::RULES
    end
  end
end
