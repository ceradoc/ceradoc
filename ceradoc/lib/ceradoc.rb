# frozen_string_literal: true

# Ceradoc - Canonical Document Model and Transformation Hub
#
# Ceradoc provides a hub-and-spoke architecture for document transformations.
# The CoreModel serves as the canonical, format-agnostic representation,
# enabling transformations between AsciiDoc, HTML, Markdown, DOCX, and more.
#
# @example Converting between formats
#   require 'ceradoc'
#   html = Ceradoc.convert("# Hello", from: :markdown, to: :html)
#
# @example Parsing and serializing
#   doc = Ceradoc.parse("# Title\n\nContent", format: :markdown)
#   html = Ceradoc.serialize(doc, to: :html)
#
# @example File-based conversion
#   doc = Ceradoc.parse_file("input.md")
#   html = Ceradoc.convert_file("input.md", to: :html)
#
# @example Manipulating documents
#   doc = Ceradoc.parse(text, format: :asciidoc)
#   html = Ceradoc.serialize(doc, to: :html)
#
# @example Building documents programmatically
#   doc = Ceradoc.build do |d|
#     d.title = "My Document"
#     d.children << Ceradoc::CoreModel::ParagraphBlock.new(content: "Hello")
#   end
#   Ceradoc.serialize(doc, to: :html)

module Ceradoc
  autoload :Facade, "#{__dir__}/ceradoc/ceradoc"

  autoload :VERSION, "#{__dir__}/ceradoc/version"
  autoload :CLI, "#{__dir__}/ceradoc/cli"
  autoload :Visitor, "#{__dir__}/ceradoc/visitor"
  autoload :LinkRewriter, "#{__dir__}/ceradoc/link_rewriter"
  autoload :RelativePath, "#{__dir__}/ceradoc/relative_path"
  autoload :I18n, "#{__dir__}/ceradoc/i18n"

  autoload :Error, "#{__dir__}/ceradoc/errors"
  autoload :UnsupportedFormatError, "#{__dir__}/ceradoc/errors"
  autoload :Logger, "#{__dir__}/ceradoc/logger"
  autoload :Warnings, "#{__dir__}/ceradoc/warnings"
  autoload :Hooks, "#{__dir__}/ceradoc/hooks"
  autoload :Query, "#{__dir__}/ceradoc/query"
  autoload :Validation, "#{__dir__}/ceradoc/validation"
  autoload :Configurable, "#{__dir__}/ceradoc/configurable"
  autoload :FormatModule, "#{__dir__}/ceradoc/format_module"
  autoload :CoreModel, "#{__dir__}/ceradoc/core_model"
  autoload :CitationSyntax, "#{__dir__}/ceradoc/citation_syntax"
  autoload :Registry, "#{__dir__}/ceradoc/registry"
  autoload :PerformanceRegression, "#{__dir__}/ceradoc/performance_regression"
  autoload :IncludeResolver, "#{__dir__}/ceradoc/include_resolver"
  autoload :IncludeSelectors, "#{__dir__}/ceradoc/include_selectors"
  autoload :ResolveIncludes, "#{__dir__}/ceradoc/resolve_includes"
  autoload :ResolveEmbeds, "#{__dir__}/ceradoc/resolve_embeds"
  autoload :ResolveSnippets, "#{__dir__}/ceradoc/resolve_snippets"
  autoload :SourceGraph, "#{__dir__}/ceradoc/source_graph"
  autoload :Incremental, "#{__dir__}/ceradoc/incremental"
  autoload :Lint, "#{__dir__}/ceradoc/lint"
  autoload :Formatter, "#{__dir__}/ceradoc/formatter"
  autoload :Pipeline, "#{__dir__}/ceradoc/pipeline"
  autoload :FormatCatalog, "#{__dir__}/ceradoc/format_catalog"
  autoload :Introspection, "#{__dir__}/ceradoc/introspection"
  autoload :Dispatch, "#{__dir__}/ceradoc/dispatch"
  autoload :Reference, "#{__dir__}/ceradoc/reference"
  autoload :AsciiDoc, "#{__dir__}/ceradoc/asciidoc"
  autoload :Markdown, "#{__dir__}/ceradoc/markdown"
  autoload :Cham, "#{__dir__}/ceradoc/cham"
  autoload :NativeMarkup, "#{__dir__}/ceradoc/native_markup"
  autoload :Selagraph, "#{__dir__}/ceradoc/selagraph"
  autoload :Latex, "#{__dir__}/ceradoc/latex"
  autoload :Rst, "#{__dir__}/ceradoc/rst"
  autoload :Odt, "#{__dir__}/ceradoc/odt"
  autoload :Docx, "#{__dir__}/ceradoc/docx"
  autoload :Oscal, "#{__dir__}/ceradoc/oscal"
  autoload :Mirror, "#{__dir__}/ceradoc/mirror"
  autoload :Html, "#{__dir__}/ceradoc/html"
  autoload :Native, "#{__dir__}/ceradoc/native"
  autoload :RactorSupport, "#{__dir__}/ceradoc/ractor_support"
  autoload :Context, "#{__dir__}/ceradoc/context"
  autoload :Batch, "#{__dir__}/ceradoc/batch"

  extend Facade

  # Take ownership of the process warning stream before anything can emit
  # into it: a dependency's diagnostic notices obey Ceradoc's logging
  # severity rather than reaching stderr ({Ceradoc::Warnings}).
  Warnings.install!

  # Load the native extension on the main Ractor at require time: a
  # worker Ractor cannot issue its own Kernel#require on Ruby 3.3.
  Native.preload

  # Publish HTML's built-in converter classes as global read-only content.
  # A worker reads the frozen class map and instantiates its own
  # stateless converter instead of relying on main-Ractor autoload state.
  Html::Converters.ensure_converters_loaded if RactorSupport.main_ractor?

  # Publish AsciiDoc's built-in serializer classes as frozen global
  # read-only content so worker Ractors can serialize without depending
  # on main-Ractor load state. Load the full model tree and serializer
  # tree before sealing so lazy AdocWrap/AdocBlock registrations are
  # included in the shared snapshot.
  if RactorSupport.main_ractor?
    AsciiDoc::Model.name
    AsciiDoc::Serializer.name
    AsciiDoc::Serializer::ElementRegistry.seal!
    AsciiDoc::Transform::ElementTransformers::AdmonitionStyles.name
    Mirror::MarkReverseBuilder.name
    Reference::Materializer::Registry.seal!
    Rst::Serializer::Serializers.name

    # Ruby 3.3 refuses autoload from a non-main Ractor. Load the
    # dependencies reached by the worker-side format lanes here so a
    # worker never has to require them itself.
    Html::HtmlConverter.name
    Html::Postprocessor.name
    Leptris::XML::XPath.name
    Leptris::HTML.name
    Lutaml::Xml::XmlAttribute.name
    Lutaml::Xml::EncodingNormalizer.name
    Lutaml::Xml::ParseSession.name
    Markdown::Schema.name
    Markdown::Schema::Definition.name
    Markdown::Schema::Loader.name
    Docx.name
    Docx::Transform::ToCoreModel.name
    Uniword::DocumentFactory.name
    Uniword::FormatDetector.name
    Uniword::Infrastructure::ZipExtractor.name
    Uniword::Docx::Package.name
    Uniword::Docx::PartLoader.name
    Uniword::Docx::PartLoader::LoadContext.name
    Uniword::Docx::PartLoader::RawPartLoader.name
    Uniword::Docx::PartLoader::XmlModelLoader.name
    Uniword::Docx::JunkClassifier.name

    # Publish the built-in materialization layers as frozen global
    # read-only content. Resolving a layer reads a format module and its
    # wire discriminator table, which only the main Ractor may autoload;
    # a worker then materializes native wire JSON without loading a format
    # itself (see Ceradoc::Native::LayerCatalog).
    Native::LayerCatalog.seal!
  end
end
