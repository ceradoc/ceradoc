# frozen_string_literal: true

module Ceradoc
  # ODT input format: typed OpenDocument text parsing model fed by a ZIP/XML
  # package parser, mapped to CoreModel through correspondence tables. No
  # ODT writer in this slice: conversion to any target goes through CoreModel.
  module Odt
    class Error < Ceradoc::Error; end
    class ParseError < Error; end

    autoload :Model, "#{__dir__}/odt/model"
    autoload :Package, "#{__dir__}/odt/package"
    autoload :Parser, "#{__dir__}/odt/parser"
    autoload :Transform, "#{__dir__}/odt/transform"

    class << self
      def parse(input, **options)
        Parser.new(diagnostics: options[:diagnostics]).parse(read_bytes(input))
      end

      # Parse and return [model, diagnostics]; malformed/encrypted input
      # yields an empty document plus a typed diagnostic.
      def parse_with_diagnostics(input)
        diagnostics = []
        model = Parser.new(diagnostics: diagnostics).parse(read_bytes(input))
        [model, diagnostics]
      rescue ParseError => e
        diagnostics << Ceradoc::Lint::Diagnostic.new(
          code: diagnostic_code_for(e), anchor: 'odt', severity: 'error',
          message: e.message
        )
        [Model::Document.new(blocks: []), diagnostics]
      end

      def parse_to_core(input, options = {})
        model = Parser.new(diagnostics: options[:diagnostics]).parse(read_bytes(input))
        Transform::ToCoreModel.transform(model)
      end

      def serialize?
        false
      end

      def serialize(_model, **_options)
        raise Ceradoc::UnsupportedFormatError,
              'ODT serialization is not supported; ODT is an input format.'
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Odt::Model::Document)
      end

      def to_core(model)
        Transform::ToCoreModel.transform(model)
      end

      def from_core_model(core)
        Transform::FromCoreModel.transform(core)
      end

      def preserves_unresolved_includes?
        false
      end

      private

      def diagnostic_code_for(error)
        message = error.message.to_s
        return 'ODT002' if message.include?('encrypted')
        return 'ODT004' if message.include?('malformed ODT XML')

        'ODT001'
      end

      def read_bytes(input)
        return input.read unless input.is_a?(String)

        string = input
        binary = string.b
        return binary if binary.start_with?("PK\x03\x04".b)

        File.file?(string) ? File.binread(string) : binary
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Odt
    FORMAT_REGISTRATION = {
      name: :odt,
      aliases: %w[odt].freeze,
      extensions: %w[.odt].freeze,
      binary: true
    }.freeze
  end
end
