# frozen_string_literal: true

module Ceradoc
  # LaTeX input format: PARG-backed parsing model only. Conversion to any
  # target format is generic through CoreModel.
  module Latex
    class Error < Ceradoc::Error; end
    class ParseError < Error; end

    autoload :Model, "#{__dir__}/latex/model"
    autoload :Parser, "#{__dir__}/latex/parser"
    autoload :TableParser, "#{__dir__}/latex/table_parser"
    autoload :Serializer, "#{__dir__}/latex/serializer"
    autoload :Transform, "#{__dir__}/latex/transform"
    # Lint rule set (#671): read by Context#lint through Lint::RULES.
    autoload :Lint, "#{__dir__}/latex/lint"

    class << self
      def parse(text, **)
        Parser.new.parse(text)
      end

      def parse_file(path, **)
        parse(File.read(path))
      end

      def parse_to_core(text, **)
        Transform::ToCoreModel.transform(parse(text))
      end

      # Serialize a document model to LaTeX source. A CoreModel tree is
      # transformed to the LaTeX model first — the same transform-then-
      # -serialize seam the Markdown and AsciiDoc lanes keep, so the
      # serializer itself only ever sees LaTeX models.
      def serialize(model, **)
        document = model.is_a?(Ceradoc::CoreModel::Base) ? to_latex_model(model) : model
        Serializer.new.serialize(document)
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Latex::Model::Document)
      end

      def to_core(model)
        Transform::ToCoreModel.transform(model)
      end

      def preserves_unresolved_includes?
        false
      end

      # Canonical formatting (#671). LaTeX needs it more than the other
      # formats: raw serialization is not a fixed point, so the layout
      # layer is what makes `fmt` stable.
      def format(text)
        Formatter::Latex.call(text)
      end

      private

      def to_latex_model(core)
        Transform::FromCoreModel.transform(core)
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Latex
    FORMAT_REGISTRATION = {
      name: :latex,
      aliases: %w[latex tex].freeze,
      extensions: %w[.tex .latex].freeze
    }.freeze
  end
end

# Declarative registration read by Ceradoc::Native::Materializer (see
# Ceradoc::Native::LayerCatalog). Constants are named so the table stays
# pure data and each one loads on the Ractor that resolves the layer.
module Ceradoc
  module Latex
    NATIVE_LAYER_REGISTRATION = {
      name: :latex,
      root: 'Ceradoc::Latex::Model::Document',
      discriminator: 'type',
      nodes: 'Ceradoc::Latex::Model::TYPE_TO_CLASS'
    }.freeze
  end
end
