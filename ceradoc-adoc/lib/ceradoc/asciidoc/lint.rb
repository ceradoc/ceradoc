# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    # AsciiDoc lint rules (#165). Each rule checks the AsciiDoc model
    # tree in a model-driven way — no text scanning. Rules self-register
    # into Ceradoc::Lint.registry when this file is loaded; adding a
    # rule is adding one file under lint/ plus its autoload here.
    #
    # NOTE: a "list starts deeper than level 1" rule is structurally
    # unobservable here — the parser canonicalizes depth markers
    # (#285), so a lone '**' list already reads as level 1 on the
    # model tree. That concern lives in the parser/serializer, not
    # in a lint.
    module Lint
      autoload :DocumentTitle, "#{__dir__}/lint/document_title"
      autoload :EmptySection, "#{__dir__}/lint/empty_section"
      autoload :Registrations, "#{__dir__}/lint/registrations"

      RULES = [DocumentTitle, EmptySection,
               *Registrations::RULES].freeze

      RULES.each { |rule| Ceradoc::Lint.registry.register(rule) }
    end
  end
end
