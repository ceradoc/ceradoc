# frozen_string_literal: true

require 'lutaml/model'

# Ceradoc - A hub-and-spoke document transformation library
#
# Ceradoc provides a unified document model (CoreModel) and transformation
# infrastructure for converting between document formats such as AsciiDoc,
# HTML, and Markdown.
#
# ## Architecture
#
# Ceradoc uses a hub-and-spoke architecture where CoreModel acts as the
# canonical document representation. Each format (AsciiDoc, HTML, Markdown)
# has its own model and transformers to/from CoreModel.
#
# ```
# Source Format → Source Model → CoreModel → Target Model → Target Format
# ```
#
# Every operation runs on a {Ceradoc::Context}, which owns the format
# registry, hooks, configuration and lint rules. The module-level API uses
# a default Context per Ractor ({Ceradoc.context}); pass `context:` or
# hold your own Context for isolated state.
#
# ## Quick Start
#
# @example Parsing documents
#   require 'ceradoc'
#
#   # Parse AsciiDoc to CoreModel
#   doc = Ceradoc.parse("= Title\n\nContent", format: :asciidoc)
#
# @example Converting between formats
#   # Convert AsciiDoc to HTML
#   html = Ceradoc.convert(adoc_text, from: :asciidoc, to: :html)
#
#   # Convert Markdown to AsciiDoc
#   adoc = Ceradoc.convert(md_text, from: :markdown, to: :asciidoc)
#
# @example Using the hooks system
#   Ceradoc::Hooks.register(:before_parse) do |content, format:|
#     puts "Parsing #{format} document..."
#     content
#   end
#
# @example Working inside a Ractor
#   Ractor.new do
#     Ceradoc.parse("# Title", format: :markdown) # its own default Context
#   end
#
# @see Ceradoc::Context The operating environment (formats, hooks, config)
# @see Ceradoc::CoreModel The canonical document model
# @see Ceradoc::Hooks Plugin lifecycle hooks system
# @see Ceradoc::FormatModule Interface contract for format modules
#
module Ceradoc
  # Base error class - defined in errors.rb
  # @see Ceradoc::Error Base error class
  # @see Ceradoc::ParseError Parsing errors with source context
  # @see Ceradoc::ValidationError Document validation errors
  # @see Ceradoc::TransformationError Model transformation errors
  # @see Ceradoc::UnsupportedFormatError Unsupported format errors

  # Facade module extended onto Ceradoc by lib/ceradoc.rb.
  module Facade
    # The default Context of the current Ractor, created on first use.
    #
    # @return [Ceradoc::Context]
    def context
      RactorSupport.fetch(:ceradoc_default_context) { Context.new }
    end

    # ---- Pipeline (delegates to Pipeline) ----

    def parse(text, format:, context: Ceradoc.context, **) = Pipeline.parse(text, format: format, context: context, **)

    def resolve_includes(document, context: Ceradoc.context, **) = Pipeline.resolve_includes(document, context: context, **)

    def resolve_embeds(document, context: Ceradoc.context, **) = Pipeline.resolve_embeds(document, context: context, **)

    def resolve_snippets(document, context: Ceradoc.context, **) = Pipeline.resolve_snippets(document, context: context, **)

    def information_graph(document, **) = Pipeline.information_graph(document, **)

    def resolve_references(document, **) = Pipeline.resolve_references(document, **)

    def rewrite_links(...) = Pipeline.rewrite_links(...)

    def convert(text, context: Ceradoc.context, **) = Pipeline.convert(text, context: context, **)

    def to_core(model, context: Ceradoc.context) = Pipeline.to_core(model, context: context)

    def serialize(model, context: Ceradoc.context, **) = Pipeline.serialize(model, context: context, **)

    def build(...) = Pipeline.build(...)

    def parse_file(path, context: Ceradoc.context, **) = Pipeline.parse_file(path, context: context, **)

    def convert_file(path, context: Ceradoc.context, **) = Pipeline.convert_file(path, context: context, **)

    # ---- Formats (delegates to the Context) ----

    def registry = context.registry

    def register_format(format_name, format_module, context: Ceradoc.context, **)
      context.register_format(format_name, format_module, **)
    end

    def get_format(format_name, context: Ceradoc.context) = context.get_format(format_name)

    def registered_formats = context.registered_formats

    def detect_format(filename) = context.detect_format(filename)

    def binary_format?(format) = context.binary_format?(format)

    def normalize_format(name) = context.normalize_format(name)

    def serialize_format?(format) = context.serialize_format?(format)

    def parse_format?(format) = context.parse_format?(format)

    def format_capabilities = context.capabilities

    def resolve_output_format(output_file, **) = context.resolve_output_format(output_file, **)

    # ---- Configuration (delegates to Configurable) ----

    def config = Configurable.configuration

    def configure(&) = Configurable.configure(&)

    # ---- Introspection (delegates to Introspection) ----

    def file_info(path) = Introspection.file_info(path)

    def validate_file(path, **) = Introspection.validate_file(path, **)

    def document_stats(doc) = Introspection.document_stats(doc)

    def describe_element(elem) = Introspection.describe_element(elem)

    # ---- Utilities that stay on the top-level façade ----

    # Strip unicode whitespace from a string.
    #
    # @param string [String] the string to strip
    # @param only [Symbol, nil] what to strip: :begin, :end, or nil for both
    # @return [String] the stripped string
    def strip_unicode(string, only: nil)
      return string if string.nil?

      case only
      when :begin
        string.sub(/^\p{Zs}+/, '')
      when :end
        string.sub(/\p{Zs}+$/, '')
      else
        string.sub(/^\p{Zs}+/, '').sub(/\p{Zs}+$/, '')
      end
    end
  end
end

# Format gems declare their registration in a frozen FORMAT_REGISTRATION
# constant; Ceradoc::Context registers every built-in format from those
# declarations (see FormatCatalog). No format mutates shared state at
# load time.
