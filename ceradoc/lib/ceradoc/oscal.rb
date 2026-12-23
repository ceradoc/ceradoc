# frozen_string_literal: true

require 'digest'
require 'json'
require 'lutaml/model'
require 'yaml'

module Ceradoc
  # OSCAL output format: projects CoreModel through the standard
  # serializer path into an OSCAL catalog (YAML, JSON, or XML).
  #
  # @example
  #   Ceradoc.convert(adoc, from: :asciidoc, to: :oscal)
  #   Ceradoc.serialize(core, to: :oscal, format: :json)
  module Oscal
    autoload :Catalog, "#{__dir__}/oscal/catalog"
    autoload :Control, "#{__dir__}/oscal/control"
    autoload :Group, "#{__dir__}/oscal/group"
    autoload :Metadata, "#{__dir__}/oscal/metadata"
    autoload :Part, "#{__dir__}/oscal/part"
    autoload :Property, "#{__dir__}/oscal/property"
    autoload :Transform, "#{__dir__}/oscal/transform"

    class << self
      def parse_to_core(_input, _options = {})
        raise Ceradoc::UnsupportedFormatError,
              'Parsing from OSCAL is not supported via the format registry.'
      end

      def serialize(document, options = {})
        catalog = Transform::FromCoreModel.transform(document, uuid: options[:uuid])
        output_format = output_format(options)

        case output_format
        when :yaml
          YAML.dump(root_hash(catalog))
        when :json
          options[:pretty] == false ? JSON.generate(root_hash(catalog)) : JSON.pretty_generate(root_hash(catalog))
        when :xml
          catalog.to_xml
        else
          raise ArgumentError, "Unsupported OSCAL output format: #{output_format.inspect}"
        end
      end

      def to_catalog(document, **)
        Transform::FromCoreModel.transform(document, **)
      end

      def to_oscal(document, **)
        to_catalog(document, **).to_hash
      end

      def handles_model?(_model)
        false
      end

      private

      def root_hash(catalog)
        { 'catalog' => catalog.to_hash }
      end

      def output_format(options)
        explicit = options[:format] || options[:oscal_format]
        return explicit.to_sym if explicit

        :yaml
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Oscal
    FORMAT_REGISTRATION = {
      name: :oscal,
      extensions: %w[.oscal .oscal.yaml .oscal.yml .oscal.json .oscal.xml].freeze
    }.freeze
  end
end
