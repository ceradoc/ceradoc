# frozen_string_literal: true

module Ceradoc
  # Selagraph input/output format: PARG-backed parsing into a typed format
  # model, with conversion to any target format generic through CoreModel.
  #
  # Selagraph is the syntax whose design makes open-ended semantics native:
  # a document declares the vocabularies it consumes (`use iso-standard`),
  # configures them in-document, carries namespaced semantic types on its
  # blocks as data (`~~ Scope` + `type: iso-standard.section.scope`), and
  # reads structured metadata back through typed interpolation.
  module Selagraph
    class Error < Ceradoc::Error; end
    class ParseError < Error; end

    autoload :Model, "#{__dir__}/selagraph/model"
    autoload :Parser, "#{__dir__}/selagraph/parser"
    autoload :Serializer, "#{__dir__}/selagraph/serializer"
    autoload :Transform, "#{__dir__}/selagraph/transform"

    class << self
      # Parse Selagraph text into the typed format model.
      def parse(text, **)
        Parser.parse(text)
      end

      def parse_file(path, **)
        parse(File.read(path))
      end

      # Parse Selagraph text straight into CoreModel.
      def parse_to_core(text, **)
        Transform::ToCoreModel.transform(parse(text))
      end

      # Serialize to Selagraph text. The hub is CoreModel, so a CoreModel
      # document is bridged through {Transform::FromCoreModel} here at the
      # module boundary; {Serializer} itself only ever sees the Selagraph
      # model, which keeps the two concerns separate.
      def serialize(model, **)
        Serializer.new.serialize(format_model(model))
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Selagraph::Model::Document)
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

      def format_model(model)
        return model if handles_model?(model)

        Transform::FromCoreModel.transform(model)
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Selagraph
    FORMAT_REGISTRATION = {
      name: :selagraph,
      aliases: %w[selagraph sel].freeze,
      extensions: %w[.sel].freeze
    }.freeze
  end
end
