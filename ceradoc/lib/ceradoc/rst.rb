# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  # reStructuredText spoke: a structural PARG grammar, a typed document
  # model and the two CoreModel transformers every format costs. Adding
  # this format touches no other format's code.
  module Rst
    class Error < ::Ceradoc::Error; end
    class ParseError < Error; end
    class TransformError < Error; end

    autoload :Model, "#{__dir__}/rst/model"
    autoload :Parser, "#{__dir__}/rst/parser"
    autoload :TableBuilder, "#{__dir__}/rst/table_builder"
    autoload :Serializer, "#{__dir__}/rst/serializer"
    autoload :Transform, "#{__dir__}/rst/transform"
    # Lint rule set (#671): read by Context#lint through Lint::RULES.
    autoload :Lint, "#{__dir__}/rst/lint"

    class << self
      # Parse reStructuredText text into the typed RST model.
      #
      # @param text [String] reStructuredText source
      # @return [Ceradoc::Rst::Model::Document]
      def parse(text, **)
        Parser.new.parse(text)
      end

      def parse_file(path, **)
        parse(File.read(path))
      end

      # Parse straight to CoreModel — the pipeline's entry point.
      #
      # @return [Ceradoc::CoreModel::DocumentElement]
      def parse_to_core(text, **)
        Transform::ToCoreModel.transform(parse(text))
      end
      alias to_core_model parse_to_core

      # Serialize an RST model (or a CoreModel document, which goes through
      # Transform::FromCoreModel first) to reStructuredText.
      #
      # @param model [Ceradoc::Rst::Model::Document, Ceradoc::CoreModel::Base]
      # @return [String]
      def serialize(model, **)
        rst_model = model.is_a?(Ceradoc::CoreModel::Base) ? from_core_model(model) : model
        Serializer.serialize(rst_model)
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Rst::Model::Base)
      end

      def to_core(model)
        Transform::ToCoreModel.transform(model)
      end

      def from_core_model(core)
        Transform::FromCoreModel.transform(core)
      end

      # reStructuredText has no include directive, so an unresolved include
      # edge cannot be represented.
      def preserves_unresolved_includes?
        false
      end

      # Canonical formatting (#671): the RST model serialized canonically
      # (title underlines re-derived), then the shared layout policy.
      def format(text)
        Formatter::Rst.call(text)
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Rst
    FORMAT_REGISTRATION = {
      name: :rst,
      aliases: %w[rst restructuredtext].freeze,
      extensions: %w[.rst].freeze
    }.freeze
  end
end

# Declarative registration read by Ceradoc::Native::Materializer (see
# Ceradoc::Native::LayerCatalog). Constants are named so the table stays
# pure data and each one loads on the Ractor that resolves the layer.
module Ceradoc
  module Rst
    NATIVE_LAYER_REGISTRATION = {
      name: :rst,
      root: 'Ceradoc::Rst::Model::Document',
      discriminator: 'type',
      nodes: 'Ceradoc::Rst::Model::Base::TYPE_TO_CLASS'
    }.freeze
  end
end
