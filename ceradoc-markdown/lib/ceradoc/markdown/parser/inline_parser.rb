# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Parser
      # Runtime inline-parser facade over the PARG artifact.
      class InlineParser < Parsanol::Parser
        def parse(io, options = {})
          Grammar.parse_inline(io, **options)
        end
      end
    end
  end
end
