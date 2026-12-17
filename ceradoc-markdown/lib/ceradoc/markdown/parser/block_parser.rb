# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Parser
      # Runtime block-parser facade over the PARG artifact
      # (grammar/ceradoc-markdown.parg — the single source of truth).
      class BlockParser < Parsanol::Parser
        def parse(input, mode_or_opts = {}, **kwargs)
          opts = mode_or_opts.is_a?(Hash) ? mode_or_opts.merge(kwargs) : kwargs
          Grammar.parse(input, **opts)
        end

        def self.parse(filename)
          new.parse(File.read(filename))
        rescue Parsanol::ParseFailed => e
          puts e.parse_failure_cause.ascii_tree
        end

        # Parse with AST post-processing (escape sequences, etc.)
        def self.parse_with_processing(content)
          ast = new.parse(content)
          AstProcessor.process(ast)
        rescue Parsanol::ParseFailed => e
          puts e.parse_failure_cause.ascii_tree
          nil
        end
      end
    end
  end
end
