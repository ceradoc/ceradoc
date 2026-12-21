# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Parser
      autoload :Base, "#{__dir__}/parser/base"
      autoload :GrammarBackend, "#{__dir__}/parser/grammar_backend"
    end
  end
end
