# frozen_string_literal: true

require 'parsanol/parg'

module Ceradoc
  module Selagraph
    # Text -> typed Selagraph model.
    #
    # The block layer is declared in grammar/ceradoc-selagraph.parg and
    # compiled into the sealed artifact; this class reads the raw capture
    # tree and builds {Model::Document}. It never emits a target format —
    # that is {Serializer}'s job — and never builds CoreModel — that is
    # {Transform::ToCoreModel}'s.
    class Parser
      GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
      SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-selagraph.parg').freeze
      ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-selagraph.artifact.json').freeze

      # The `type:` suffix that turns a section's `~~~` children into terms.
      # Read off the section's *declared* semantic type, which is the whole
      # point of a typed section: the vocabulary decides what a child means.
      TERMS_TYPE_SUFFIX = '.terms_and_defs'

      # A `~~~` heading is a term when its parent section is a terms section.
      TERM_FIELD_KEYS = %w[alt deprecated domain def example language source r].freeze

      autoload :InlineBuilder, "#{__dir__}/parser/inline_builder"
      autoload :TreeBuilder, "#{__dir__}/parser/tree_builder"

      class << self
        def parse(source)
          new.parse(source)
        end

        # Parsed grammar state is per Ractor: the artifact carries mutable
        # caches that cannot cross a Ractor boundary.
        def artifact
          RactorSupport.fetch(:selagraph_grammar_artifact) do
            Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
          end
        end
      end

      def parse(source)
        @artifact = self.class.artifact
        raw = @artifact.parse('document', source.to_s)
        nodes = list_of(dig(raw, :document, :blocks))
        document = Model::Document.new(blocks: [])
        document.shebang = shebang_of(dig(raw, :document, :shebang))
        document.blocks = TreeBuilder.new(self).build(nodes)
        document
      end

      # Parse a text run into inline model nodes. Falls back to a single
      # Text node when the run does not fully match, so an exotic line never
      # loses content.
      def parse_inlines(text)
        text = text.to_s
        return [] if text.empty?

        @artifact ||= self.class.artifact
        raw = @artifact.parse('inline', text)
        # The `inline` entry's root capture is `content` directly.
        nodes = list_of(raw.is_a?(Hash) ? raw[:content] : nil)
        return [Model::Text.new(text: text)] if nodes.empty?

        nodes.filter_map { |node| InlineBuilder.new(node, self).build }
      rescue Parsanol::ParseFailed
        [Model::Text.new(text: text)]
      end

      # Parse an expression's text into its typed AST. Text the expression
      # parser cannot read yields nil: the model keeps the source text and
      # the evaluator reports the parse error as a diagnostic rather than
      # failing the document parse.
      def parse_expression(text)
        Expression::Parser.parse(text.to_s)
      rescue Expression::ParseError
        nil
      end

      private

      # ---- raw-tree access ----
      # A capture is either a {Parsanol::Slice} (a terminal) or a Hash whose
      # keys are capture names; a repeated capture is an Array of those.

      def dig(node, *keys)
        keys.reduce(node) do |current, key|
          return nil unless current.is_a?(Hash) && current.key?(key)

          current[key]
        end
      end

      def list_of(node)
        node.nil? ? [] : Array(node)
      end

      def shebang_of(node)
        return nil if node.nil?

        Model::Shebang.new(text: text_of(node))
      end

      def text_of(node)
        case node
        when Parsanol::Slice then node.to_s
        when Hash
          return text_of(node.values.first) if node.size == 1

          node.values.filter_map { |value| text_of(value) }.join
        when Array then node.filter_map { |value| text_of(value) }.join
        else node.to_s
        end
      end
    end
  end
end
