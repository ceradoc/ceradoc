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

      def serialize(model, **)
        Serializer.new.serialize(model)
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Latex::Model::Document)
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
