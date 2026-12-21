# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Parser
      # Compatibility facade over the shared Rust PARG parser. The Ruby-side
      # parser implementation has been removed (#543); parsing goes through
      # the native engine's raw capture tree.
      class Base
        def self.parse_file(filename)
          parse(File.read(filename))
        end

        def self.parse(string)
          GrammarBackend.parse(string)
        end

        def parse(string, **)
          self.class.parse(string)
        end
      end
    end
  end
end
