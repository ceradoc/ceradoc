# frozen_string_literal: true

require 'parsanol'
require 'parsanol/parg'

module Ceradoc
  module Markdown
    module Parser
      autoload :InlinePostProcessor, "#{__dir__}/parser/inline_post_processor"
      autoload :HTML_ENTITIES, "#{__dir__}/parser/html_entities"
      autoload :GrammarAtom, "#{__dir__}/parser/grammar_runtime"
      autoload :Ign, "#{__dir__}/parser/grammar_runtime"
      autoload :Const, "#{__dir__}/parser/grammar_runtime"
      autoload :Nesting, "#{__dir__}/parser/grammar_runtime"
      autoload :Inline, "#{__dir__}/parser/grammar_runtime"

      # Compatibility namespace for the removed Ruby-side Markdown grammar
      # (#543). Parsing is native-first; custom semantic inline parsing is
      # served through the native PARG artifact where available.
      class InlineParser
        def parse(_io, _options = {})
          raise NotImplementedError, 'Markdown inline parsing is handled by the native engine'
        end
      end

      module Grammar
        GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
        SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.parg').freeze
        ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.artifact.json').freeze
        BINDINGS_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.bindings.yml').freeze

        def self.parse(input, **)
          Ceradoc::Markdown.parse(input)
        end

        def self.parse_inline(input, **)
          Ceradoc::Markdown.parse(input)
        end

        def self.parse_metanorma_inline(input, **)
          postprocess_inline(artifact.parse('metanorma_inline', input, **))
        end

        def self.postprocess_inline(raw)
          InlinePostProcessor.process(raw)
        end

        def self.artifact
          Parser.const_get(:Nesting)
          # Parsed grammar state is per Ractor: the artifact carries
          # mutable caches that cannot cross a Ractor boundary.
          RactorSupport.fetch(:markdown_grammar_artifact) do
            Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
          end
        end

        def self.atom(rule)
          atoms = RactorSupport.fetch(:markdown_grammar_atoms) { {} }
          atoms[rule] ||= artifact.send(:compiler).atom_for(rule)
        end

        def self.model_bindings
          JSON.parse(File.read(ARTIFACT_PATH))['model_bindings']
        end

        def self.compile_source
          bindings = model_bindings
          Ceradoc::Native.compile_artifact(
            File.read(SOURCE_PATH), bindings && JSON.generate(bindings)
          )
        end
      end
    end
  end
end
