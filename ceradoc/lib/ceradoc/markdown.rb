# frozen_string_literal: true

# ceradoc-markdown - Markdown document model, parser, and serializer
#
# This gem provides Markdown support for the Ceradoc document processing library.
# It includes:
# - Markdown Document Model (Ceradoc::Markdown::*)
# - Markdown Parser (CommonMark-compliant, Parsanol-based)
# - Markdown Serializer (round-trip capable)
# - Kramdown extensions support (IAL, ALD, math, TOC)
#
# @example Basic usage
#   require 'ceradoc/markdown'
#
#   # Parse Markdown content
#   document = Ceradoc::Markdown.parse("# Title\n\nContent")
#
#   # Serialize back to Markdown
#   output = Ceradoc::Markdown.serialize(document)

require 'parsanol'
require 'parsanol/convenience'
require 'lutaml/model'

# Ceradoc document transformation library.
module Ceradoc
  # Markdown document model, parser, and serializer.
  module Markdown
    # Error classes
    autoload :Errors, 'ceradoc/markdown/errors'
    autoload :VERSION, 'ceradoc/markdown/version'

    # Autoload model classes
    autoload :Base, 'ceradoc/markdown/model/base'
    autoload :Document, 'ceradoc/markdown/model/document'
    autoload :Heading, 'ceradoc/markdown/model/heading'
    autoload :Paragraph, 'ceradoc/markdown/model/paragraph'
    autoload :Text, 'ceradoc/markdown/model/text'

    # Registration side effect: loading registers rules into Ceradoc::Lint.registry.
    autoload :Lint, 'ceradoc/markdown/lint'
    autoload :List, 'ceradoc/markdown/model/list'
    autoload :ListItem, 'ceradoc/markdown/model/list_item'
    autoload :CodeBlock, 'ceradoc/markdown/model/code_block'
    autoload :Blockquote, 'ceradoc/markdown/model/blockquote'
    autoload :Link, 'ceradoc/markdown/model/link'
    autoload :Image, 'ceradoc/markdown/model/image'
    autoload :HorizontalRule, 'ceradoc/markdown/model/horizontal_rule'
    autoload :Table, 'ceradoc/markdown/model/table'
    autoload :Emphasis, 'ceradoc/markdown/model/emphasis'
    autoload :Strong, 'ceradoc/markdown/model/strong'
    autoload :Code, 'ceradoc/markdown/model/code'
    autoload :DefinitionList, 'ceradoc/markdown/model/definition_list'
    autoload :DefinitionTerm, 'ceradoc/markdown/model/definition_term'
    autoload :DefinitionItem, 'ceradoc/markdown/model/definition_item'
    autoload :Footnote, 'ceradoc/markdown/model/footnote'
    autoload :FootnoteReference, 'ceradoc/markdown/model/footnote_reference'
    autoload :Abbreviation, 'ceradoc/markdown/model/abbreviation'
    autoload :AttributeList, 'ceradoc/markdown/model/attribute_list'
    autoload :Math, 'ceradoc/markdown/model/math'
    autoload :Extension, 'ceradoc/markdown/model/extension'
    autoload :ExtensionBlock, 'ceradoc/markdown/model/extension_block'
    autoload :Strikethrough, 'ceradoc/markdown/model/strikethrough'
    autoload :Highlight, 'ceradoc/markdown/model/highlight'
    autoload :Subscript, 'ceradoc/markdown/model/subscript'
    autoload :Superscript, 'ceradoc/markdown/model/superscript'
    autoload :Underline, 'ceradoc/markdown/model/underline'
    autoload :CrossReference, 'ceradoc/markdown/model/cross_reference'
    autoload :NamedValue, 'ceradoc/markdown/model/named_value'
    autoload :Comment, 'ceradoc/markdown/model/comment'
    autoload :Admonition, 'ceradoc/markdown/model/admonition'
    autoload :ExampleBlock, 'ceradoc/markdown/model/example_block'
    autoload :OpenBlock, 'ceradoc/markdown/model/open_block'
    autoload :Sidebar, 'ceradoc/markdown/model/sidebar'
    autoload :Verse, 'ceradoc/markdown/model/verse'
    autoload :Pass, 'ceradoc/markdown/model/pass'
    autoload :Literal, 'ceradoc/markdown/model/literal'
    autoload :HardLineBreak, 'ceradoc/markdown/model/hard_line_break'
    autoload :Include, 'ceradoc/markdown/model/include'
    autoload :Embed, 'ceradoc/markdown/model/embed'

    # Declarative schemas + generated classes; hand-written behavior modules
    autoload :Schema, 'ceradoc/markdown/schema'
    autoload :Behaviors, 'ceradoc/markdown/behaviors'

    # Serializer
    autoload :Serializer, 'ceradoc/markdown/serializer'
    autoload :ParserUtil, 'ceradoc/markdown/parser_util'
    autoload :Directives, 'ceradoc/markdown/directives'

    # TOC Generator
    autoload :TocGenerator, 'ceradoc/markdown/toc_generator'

    autoload :Parser, 'ceradoc/markdown/parser'
    autoload :MetanormaInlineParser, 'ceradoc/markdown/metanorma_inline_parser'
    autoload :MetanormaInput, 'ceradoc/markdown/metanorma_input'
    autoload :Serialization, 'ceradoc/markdown/serialization'
    # This format's native materialization layer (#610).
    autoload :NativeLayer, 'ceradoc/markdown/native_layer'

    # CoreModel transformers
    module Transform
      autoload :TextExtraction, 'ceradoc/markdown/transform/text_extraction'
      autoload :ToCoreModel, 'ceradoc/markdown/transform/to_core_model'
      autoload :FromCoreModel, 'ceradoc/markdown/transform/from_core_model'
      autoload :EngineDegradation, 'ceradoc/markdown/transform/engine_degradation'
    end

    class << self
      # Parse Markdown content into a Document model
      #
      # @param content [String] The Markdown content to parse
      # @return [Ceradoc::Markdown::Document] The parsed document model
      def parse(content, options = {})
        raise LoadError, 'ceradoc native extension is required' unless Native.available?

        profile = options[:markup_profile]
        content = NativeMarkup.normalize(content, format: :markdown, profile: profile) if profile
        Native.parse_markdown_model(content)
      end

      def native_parse_document(content)
        parse(content)
      end

      # Parse raw AST (for debugging) through the native engine.
      def parse_ast(content)
        parse(content)
      end

      # Parse Markdown from a file
      #
      # @param filename [String] Path to the Markdown file
      # @param options [Hash] Parsing options (see #parse)
      # @return [Array] The parsed AST
      def from_file(filename, **options)
        content = File.read(filename)
        parse(content, options)
      end

      # Parse inline Markdown content through the native engine.
      def parse_inline(content)
        parse(content)
      end

      # Serialize a document model to Markdown string
      #
      # @param document [Ceradoc::Markdown::Document] The document to serialize
      # @param options [Hash] Serialization options
      # @return [String] The Markdown output
      def serialize(document, options = {})
        guard_nested_table_cell_content!(document, options)

        # Pinned-engine degradation — delete with
        # Transform::EngineDegradation. The native fast path bypasses
        # FromCoreModel, so the degradation has to happen here too.
        document = Transform::EngineDegradation.apply(document) if document.is_a?(Ceradoc::CoreModel::Base)

        if options.empty?
          native = native_serialize_document(document)
          return native if native
        end

        document = Transform::FromCoreModel.transform(document) if document.is_a?(Ceradoc::CoreModel::Base)
        Serializer.serialize(document, options)
      end

      # GFM table cells can only carry inline content. Nested typed blocks
      # (paragraphs, lists, sections, tables) in a cell are refused with an
      # explicit policy error instead of silently flattening them away.
      def guard_nested_table_cell_content!(document, options)
        return unless document.is_a?(Ceradoc::CoreModel::Base)
        return unless nested_table_cell_content?(document)

        message = 'MDTBL001: Markdown table cells cannot represent nested block content'
        diagnostics = options[:diagnostics]
        if diagnostics.is_a?(Array)
          diagnostics << Ceradoc::Lint::Diagnostic.new(
            code: 'MDTBL001', anchor: 'table', severity: 'error', message: message
          )
        end
        raise Errors::UnsupportedFeatureError, message
      end

      def nested_table_cell_content?(node, seen = {}.compare_by_identity)
        return false unless node.is_a?(Ceradoc::CoreModel::Base)
        return false if seen[node]

        seen[node] = true
        if node.is_a?(Ceradoc::CoreModel::Table)
          return Array(node.rows).any? do |row|
            Array(row.cells).any? do |cell|
              Array(cell.children).any? { |child| block_cell_child?(child) }
            end
          end
        end
        return false unless node.is_a?(Ceradoc::CoreModel::HasChildren)

        Array(node.children).any? { |child| nested_table_cell_content?(child, seen) }
      end

      def block_cell_child?(child)
        child.is_a?(Ceradoc::CoreModel::StructuralElement) ||
          child.is_a?(Ceradoc::CoreModel::Block) ||
          child.is_a?(Ceradoc::CoreModel::ListBlock) ||
          child.is_a?(Ceradoc::CoreModel::Table) ||
          child.is_a?(Ceradoc::CoreModel::Image)
      end

      # Shared-engine serialization lane (#542/#543): format-model JSON ->
      # Markdown text through the Rust serializer; CoreModel goes through
      # the Rust FromCoreModel first.
      def native_serialize_document(document)
        raise LoadError, 'ceradoc native extension is required' unless Native.available?

        if document.is_a?(Ceradoc::CoreModel::Base)
          format_model = Native.md_from_core_model(document)
        elsif document.is_a?(Ceradoc::Markdown::Base)
          format_model = document
        else
          return nil
        end
        Native.serialize_markdown_document(format_model)
      end

      # Markdown preserves unresolved include edges as HTML comments
      # (Transform::FromCoreModel#transform_include) — lossy formatting,
      # but never silent content loss.
      def preserves_unresolved_includes?
        true
      end

      # Check if this format can transform the given model to CoreModel
      #
      # @param model [Object] The model to check
      # @return [Boolean] true if this format handles the model type
      def handles_model?(model)
        model.is_a?(Ceradoc::Markdown::Base)
      end

      # Transform Markdown model to CoreModel
      #
      # @param document [Ceradoc::Markdown::Document] The Markdown document
      # @return [Ceradoc::CoreModel::StructuralElement] The CoreModel document
      def to_core_model(document)
        Transform::ToCoreModel.transform(document)
      end
      alias to_core to_core_model

      # Parse and transform to CoreModel in one step
      #
      # @param content [String] The Markdown content
      # @return [Ceradoc::CoreModel::StructuralElement] The CoreModel document
      def parse_to_core(content, markup_profile: nil, **)
        raise LoadError, 'ceradoc native extension is required' unless Native.available?

        content = NativeMarkup.normalize(content, format: :markdown, profile: markup_profile) if markup_profile
        return Directives.to_core(content) if Directives.directive_source?(content)

        Native.md_to_core_model(Native.parse_markdown_model(content))
      end

      def native_parse_to_core_document(content)
        parse_to_core(content)
      end

      # Transform CoreModel to Markdown model
      #
      # @param core_document [Ceradoc::CoreModel::StructuralElement] The CoreModel document
      # @return [Ceradoc::Markdown::Document] The Markdown document
      def from_core_model(core_document)
        Transform::FromCoreModel.transform(core_document)
      end
    end
  end

  # Opt-in: replace the hand-written model classes with the ones generated
  # from ceradoc-markdown/schemas/*.yml (see Ceradoc::Markdown::Schema).
  Markdown::Schema.install! if ENV['CERADOC_MARKDOWN_GENERATED'] == '1'

  # Data-serialization registry + generated mappings (#389): the
  # markdown mirror of CoreModel::Serialization. Load-time side effect
  # (the walker const_gets every model constant), triggered after all
  # model autoloads above are registered.
  Markdown.const_get(:Serialization)

  # Declarative registration read by Ceradoc::Context (see FormatCatalog).
  module Markdown
    FORMAT_REGISTRATION = {
      name: :markdown,
      aliases: %w[md markdown mdown mkd].freeze,
      extensions: %w[.md .markdown .mdown .mkd].freeze
    }.freeze
  end
end

# Declarative registration read by Ceradoc::Native::Materializer (see
# Ceradoc::Native::LayerCatalog). Constants are named so the table stays
# pure data and each one loads on the Ractor that resolves the layer.
module Ceradoc
  module Markdown
    NATIVE_LAYER_REGISTRATION = {
      name: :md,
      root: 'Ceradoc::Markdown::Document',
      discriminator: 'model',
      nodes: 'Ceradoc::Markdown::Serialization::TYPE_TO_CLASS',
      normalizers: %w[Ceradoc::Markdown::NativeLayer].freeze
    }.freeze
  end
end
