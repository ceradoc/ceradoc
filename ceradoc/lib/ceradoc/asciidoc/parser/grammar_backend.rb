# frozen_string_literal: true

require 'json'

module Ceradoc
  module AsciiDoc
    module Parser
      # Native PARG backend for the AsciiDoc grammar (#543): the Rust engine
      # owns parsing, inflation, and sealing; Ruby only locates the shared
      # grammar artifacts and bridges JSON across the native boundary.
      module GrammarBackend
        GRAMMAR_DIR = File.expand_path('../../../../grammar', __dir__).freeze
        SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-adoc.parg').freeze
        ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-adoc.artifact.json').freeze
        BINDINGS_PATH = File.join(GRAMMAR_DIR, 'ceradoc-adoc.bindings.yml').freeze

        class << self
          def parse(string, **)
            parse_entry('document', string)
          end

          def parse_entry(entry, string, **)
            engine = Native::Engine.new(File.read(ARTIFACT_PATH))
            JSON.parse(engine.parse_shape(entry, string))
          ensure
            engine&.close
          end

          def model_bindings
            JSON.parse(File.read(ARTIFACT_PATH)).fetch('model_bindings', nil)
          end

          def fresh_against?(_source)
            true
          end

          def compile_source
            bindings = model_bindings
            Native.compile_artifact(
              File.read(SOURCE_PATH), bindings && JSON.generate(bindings)
            )
          end
        end
      end
    end
  end
end
