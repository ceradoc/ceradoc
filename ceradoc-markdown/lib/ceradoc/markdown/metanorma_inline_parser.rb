# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Opt-in semantic inline grammar facade over the PARG
    # `metanorma_inline` artifact entry.
    class MetanormaInlineParser < Parser::InlineParser
      def parse(io, options = {})
        Parser::Grammar.parse_metanorma_inline(io, **options)
      end
    end
  end
end
