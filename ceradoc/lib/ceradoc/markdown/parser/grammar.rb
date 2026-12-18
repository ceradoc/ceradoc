# frozen_string_literal: true

require 'parsanol'
require 'parsanol/parg'

module Ceradoc
  module Markdown
    module Parser
      # The compiled PARG artifact for the block grammar
      # (grammar/ceradoc-markdown.parg is the single source of truth).
      module Grammar
        GRAMMAR_DIR = File.expand_path('../../../../grammar', __dir__)
        SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.parg')
        ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.artifact.json')
        BINDINGS_PATH = File.join(GRAMMAR_DIR, 'ceradoc-markdown.bindings.yml')

        class << self
          def artifact
            Parser.const_get(:Nesting)
            @artifact ||= Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
          end

          # Parse block markdown to the same tree shape the DSL grammar
          # produces (slices intact).
          def parse(input, **)
            artifact.parse('document', input, **)
          end

          # Parse inline markdown through the PARG inline entry, then run
          # the AST-phase inline normalisation (entity/code capture decoding
          # and CommonMark emphasis resolution).
          def parse_inline(input, **)
            postprocess_inline(artifact.parse('inline', input, **))
          end

          # Parse Metanorma-flavoured inline markdown (semantic links/images).
          def parse_metanorma_inline(input, **)
            postprocess_inline(artifact.parse('metanorma_inline', input, **))
          end

          def postprocess_inline(raw)
            InlinePostProcessor.process(raw)
          end

          # A named rule's atom, for the custom atoms that apply
          # grammar rules from inside Ruby-tier matching.
          def atom(rule)
            (@atoms ||= {})[rule] ||= artifact.send(:compiler).atom_for(rule)
          end

          # The rule -> model table embedded in the artifact (nil if none).
          def model_bindings
            artifact.envelope['model_bindings']
          end

          # Compile the .parg to its artifact JSON text, embedding the
          # bindings sidecar (validated by the core loader, embedded and
          # checksum-sealed by parsanol's ModelBindings).
          def compile_source
            document = Parsanol::PARG::Parser.new(File.read(SOURCE_PATH)).parse
            envelope = Parsanol::PARG::Compiler.compile(document).envelope
            envelope = Parsanol::PARG::ModelBindings.embed(envelope, Ceradoc::BindingInflater.load_table(BINDINGS_PATH))
            Parsanol::PARG::Compiler.seal_json(envelope)
          end
        end
      end
    end
  end
end
