# frozen_string_literal: true

require 'uniword'

# Ceradoc::Docx provides DOCX (OOXML) format support for Ceradoc.
#
# Transforms Uniword::Wordprocessingml model trees into
# Ceradoc::CoreModel, enabling DOCX → AsciiDoc and DOCX → Markdown
# conversion via the hub-and-spoke architecture.
#
# @example Convert DOCX to AsciiDoc
#   Ceradoc.convert("input.docx", from: :docx, to: :asciidoc)
#
# @example Parse DOCX to CoreModel
#   core = Ceradoc::Docx.parse_to_core("input.docx")
#
module Ceradoc
  module Docx
    autoload :VERSION, 'ceradoc/docx/version'
    autoload :Transform, 'ceradoc/docx/transform'
    autoload :RactorCompat, 'ceradoc/docx/ractor_compat'

    RactorCompat.install

    class << self
      # Parse a DOCX input to CoreModel
      #
      # @param input [String, IO, Uniword::Wordprocessingml::DocumentRoot]
      #   Path to .docx file, IO stream, or pre-parsed Uniword document
      # @param _options [Hash] additional options (reserved)
      # @return [Ceradoc::CoreModel::StructuralElement] CoreModel document
      def parse_to_core(input, _options = {})
        document = coerce_to_document(input)
        Transform::ToCoreModel.transform(document)
      end

      # Parse a DOCX input to Uniword model (no CoreModel conversion)
      #
      # @param input [String, IO] path to .docx file or IO stream
      # @return [Uniword::Wordprocessingml::DocumentRoot] Uniword document model
      def parse(input, _options = {})
        coerce_to_document(input)
      end

      # Whether this format supports serialization
      def serialize?
        true
      end

      # Serialize CoreModel to DOCX
      #
      # @param core_model [Ceradoc::CoreModel::Base] CoreModel document
      # @param options [Hash] serialization options
      # @option options [String] :output_path Path to write .docx file
      # @return [String, Uniword::Wordprocessingml::DocumentRoot]
      #   Returns the output path if :output_path given, otherwise the DocumentRoot
      def serialize(core_model, **options)
        document = Transform::FromCoreModel.transform(core_model)
        ensure_main_ractor_save!(options)

        if options[:output_path]
          document.save(options[:output_path])
          options[:output_path]
        elsif options[:to_io]
          io = options[:to_io]
          document.save(io.path)
          io
        else
          document
        end
      end

      private

      # Writing a package walks OOXML mappings Lutaml has not resolved on
      # the main Ractor, and its import bookkeeping is a class-level Hash
      # a worker cannot read (lutaml/lutaml#1927). Building the document
      # model works anywhere; only the save does not.
      def ensure_main_ractor_save!(options)
        return unless options[:output_path] || options[:to_io]
        return if Ceradoc::RactorSupport.main_ractor?

        raise Ceradoc::Error,
              'DOCX save-to-file needs Lutaml import state that a non-main ' \
              'Ractor cannot read (lutaml/lutaml#1927); save from the main ' \
              'Ractor, or serialize to the document model instead'
      end

      def coerce_to_document(input)
        case input
        when Uniword::Wordprocessingml::DocumentRoot
          input
        when String
          raise ArgumentError, "File not found: #{input}" unless File.exist?(input)

          Uniword::DocumentFactory.from_file(input)

        when IO, StringIO
          Uniword::DocumentFactory.from_io(input)
        else
          raise ArgumentError,
                "Expected file path, IO, or DocumentRoot, got #{input.class}"
        end
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Docx
    FORMAT_REGISTRATION = {
      name: :docx,
      aliases: %w[docx].freeze,
      extensions: %w[.docx].freeze,
      binary: true
    }.freeze
  end
end
