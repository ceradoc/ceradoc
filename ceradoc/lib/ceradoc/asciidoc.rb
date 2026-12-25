# frozen_string_literal: true

require 'parsanol'
require 'lutaml/model'
module Ceradoc
  # Utility module autoload
  autoload :Util, "#{__dir__}/util"

  module AsciiDoc
    # Base error class for AsciiDoc gem, inheriting from Ceradoc::Error
    # for consistent error handling across all gems
    class Error < Ceradoc::Error; end
  end
end

# Autoload version and parse error
module Ceradoc
  module AsciiDoc
    autoload :VERSION, "#{__dir__}/asciidoc/version"
    autoload :ParseError, "#{__dir__}/asciidoc/parse_error"
  end
end

# Autoload main components (lazy loading)
module Ceradoc
  module AsciiDoc
    autoload :DelimiterMapping, "#{__dir__}/asciidoc/delimiter_mapping"
    autoload :TypographicQuotes, "#{__dir__}/asciidoc/typographic_quotes"
    autoload :Model, "#{__dir__}/asciidoc/model"
    autoload :Parser, "#{__dir__}/asciidoc/parser"
    autoload :Transformer, "#{__dir__}/asciidoc/transformer"
    # Registration side effect: loading registers rules into Ceradoc::Lint.registry.
    autoload :Lint, "#{__dir__}/asciidoc/lint"
    autoload :Formatter, "#{__dir__}/asciidoc/formatter"
    autoload :Serializer, "#{__dir__}/asciidoc/serializer"
    autoload :Transform, "#{__dir__}/asciidoc/transform"
    autoload :Builder, "#{__dir__}/asciidoc/builder"
    autoload :MetanormaInput, "#{__dir__}/asciidoc/metanorma_input"
    # Registration is a load-time side effect.
    autoload :ReferenceMaterializers, "#{__dir__}/asciidoc/reference_materializers"
    # This format's native materialization layer (#610).
    autoload :NativeLayer, "#{__dir__}/asciidoc/native_layer"
  end
end

# Now define the module methods after all dependencies are loaded
module Ceradoc
  module AsciiDoc
    class << self
      # Parse AsciiDoc text and return an AsciiDoc document model
      #
      # @param text [String] AsciiDoc content to parse
      # @return [Ceradoc::AsciiDoc::Model::Document] Parsed document model
      def parse(text, markup_profile: nil, **)
        raise LoadError, 'ceradoc native extension is required' unless Native.available?

        text = NativeMarkup.normalize(text, format: :asciidoc, profile: markup_profile) if markup_profile
        Native::Engine.shared(Parser::GrammarBackend::ARTIFACT_PATH).parse_document_model(text)
      end

      # Parse AsciiDoc text and convert to CoreModel
      #
      # @param text [String] AsciiDoc content to parse
      # @return [Ceradoc::CoreModel::Document] CoreModel document
      def parse_to_core(text, markup_profile: nil, **)
        raise LoadError, 'ceradoc native extension is required' unless Native.available?

        text = NativeMarkup.normalize(text, format: :asciidoc, profile: markup_profile) if markup_profile
        Native::Engine.shared(Parser::GrammarBackend::ARTIFACT_PATH).parse_to_core_rich_model(text)
      end

      def custom_admonition_styles?
        Transform::ElementTransformers::AdmonitionStyles.custom.any?
      rescue NameError
        false
      end

      # Check if this format can transform the given model to CoreModel
      #
      # @param model [Object] The model to check
      # @return [Boolean] true if this format handles the model type
      def handles_model?(model)
        model.is_a?(Ceradoc::AsciiDoc::Model::Base)
      end

      # Transform an AsciiDoc model to CoreModel
      #
      # @param document [Ceradoc::AsciiDoc::Model::Base] AsciiDoc document model
      # @return [Ceradoc::CoreModel::Base] CoreModel
      def to_core(document)
        Transform::ToCoreModel.transform(document)
      end

      # Canonical-format AsciiDoc text (#110): parse to the model
      # tree, serialize, and normalize inter-block whitespace.
      #
      # @param text [String] AsciiDoc content
      # @return [String] canonically formatted AsciiDoc
      def format(text)
        Formatter.call(text)
      end

      # Serialize a document model to AsciiDoc string
      #
      # @param document [Ceradoc::AsciiDoc::Model::Document, Ceradoc::CoreModel::Base]
      #   Document model to serialize
      # @param options [Hash] Serialization options forwarded to the serializer
      # @return [String] AsciiDoc representation
      def serialize(document, options = {})
        case document
        when Ceradoc::CoreModel::Base
          # Pinned-engine degradation — delete with
          # Transform::EngineDegradation. The native fast path bypasses
          # FromCoreModel, so the degradation has to happen here too.
          document = Transform::EngineDegradation.apply(document)

          serialized = native_serialize_document(document, options)
          return serialized if serialized

          # Convert CoreModel to AsciiDoc model first
          adoc_model = Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(document)
          Serializer.serialize(adoc_model, options)
        else
          document.to_adoc
        end
      end

      # Shared-engine serialization lane (#543): CoreModel -> AsciiDoc text
      # through the Rust FromCoreModel + serializer ports. Falls back to the
      # pure-Ruby serializer on any native failure; `CERADOC_NATIVE=0`
      # disables it.
      def native_serialize_document(document, options)
        return nil if ENV['CERADOC_NATIVE'] == '0'
        return nil unless options.empty?
        return nil unless Native.available?

        engine = Native::Engine.shared(Parser::GrammarBackend::ARTIFACT_PATH)
        engine.serialize_core_to_adoc(document.to_json)
      rescue StandardError
        nil
      end

      # AsciiDoc round-trips include:: directives natively — graph-mode
      # documents serialize losslessly, no hydration required.
      def preserves_unresolved_includes?
        true
      end
    end

    # Backward-compatible aliases for model classes
    # These allow tests and legacy code to use Ceradoc::AsciiDoc::Document
    # instead of Ceradoc::AsciiDoc::Model::Document
    Base = Model::Base
    Document = Model::Document
    Section = Model::Section
    Paragraph = Model::Paragraph
    TextElement = Model::TextElement
    Title = Model::Title
    Header = Model::Header
    Admonition = Model::Admonition
    Table = Model::Table
    TableRow = Model::TableRow
    TableCell = Model::TableCell
    Term = Model::Term
    Break = Model::Break
    Audio = Model::Audio
    Video = Model::Video
    Bibliography = Model::Bibliography
    BibliographyEntry = Model::BibliographyEntry
    CommentBlock = Model::CommentBlock
    CommentLine = Model::CommentLine
    LineBreak = Model::LineBreak
    Include = Model::Include
    Attribute = Model::Attribute
    AttributeList = Model::AttributeList
    Author = Model::Author
    Revision = Model::Revision
    NamedAttribute = Model::NamedAttribute
    ContentList = Model::ContentList
    Tag = Model::Tag
    Highlight = Model::Highlight
    DocumentAttributes = Model::DocumentAttributes

    # Namespace aliases for nested modules
    Inline = Model::Inline
    Block = Model::Block
    List = Model::List
    Image = Model::Image

    # Module aliases for mixins
    Anchorable = Model::Anchorable
    Attached = Model::Attached
    Spacing = Model::Spacing
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module AsciiDoc
    FORMAT_REGISTRATION = {
      name: :asciidoc,
      aliases: %w[adoc asciidoc].freeze,
      extensions: %w[.adoc .asciidoc].freeze
    }.freeze
  end
end

# Declarative registration read by Ceradoc::Native::Materializer (see
# Ceradoc::Native::LayerCatalog). Constants are named so the table stays
# pure data and each one loads on the Ractor that resolves the layer.
module Ceradoc
  module AsciiDoc
    NATIVE_LAYER_REGISTRATION = {
      name: :adoc,
      root: 'Ceradoc::AsciiDoc::Model::Document',
      discriminator: 'model',
      nodes: 'Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS',
      normalizers: %w[Ceradoc::AsciiDoc::NativeLayer].freeze,
      restorers: %w[Ceradoc::AsciiDoc::NativeLayer].freeze
    }.freeze
  end
end

# Backward-compatibility: Ceradoc::Model is now Ceradoc::AsciiDoc::Model
# This alias is provided for legacy code that hasn't been updated
Ceradoc::Model = Ceradoc::AsciiDoc::Model unless defined?(Ceradoc::Model)

# Trigger the reference-materializer registration side effect.
Ceradoc::AsciiDoc.const_get(:ReferenceMaterializers)
