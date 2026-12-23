# frozen_string_literal: true

module Ceradoc
  module Html
    # HTML lint rules: model-driven checks over the parsed CoreModel
    # element array that Ceradoc::Html.parse produces. RULES is a
    # declaration a Context's lint registry picks up.
    module Lint
      autoload :Registrations, "#{__dir__}/lint/registrations"

      RULES = Registrations::RULES
    end
  end
end
