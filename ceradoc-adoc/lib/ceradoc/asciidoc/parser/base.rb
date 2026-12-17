# frozen_string_literal: true

require 'parsanol'
require 'parsanol/convenience'

module Ceradoc
  module AsciiDoc
    module Parser
      class Base < Parsanol::Parser
        # Parse an AsciiDoc file
        # @param filename [String] The filename of the Asciidoc file to parse
        # @return [Hash] The parsed AST object
        def self.parse_file(filename)
          parse(File.read(filename))
        end

        # Parse an AsciiDoc string
        # @param string [String] The Asciidoc string to parse
        # @return [Hash] The parsed AST object
        def self.parse(string)
          new.parse(string)
        rescue Parsanol::ParseFailed => e
          warn e.parse_failure_cause.ascii_tree
        end

        # The compiled PARG artifact (grammar/ceradoc-adoc.parg, the
        # single source of truth) is the parse backend.
        def parse(string, **)
          GrammarBackend.parse(string, **)
        end
      end
    end
  end
end
