# frozen_string_literal: true

module Ceradoc
  # First-class CHAM format: one typed model for the native cham.md and
  # cham.adoc syntax representations. Parser/serializer/validation/transform
  # are separate from the model; input representation is selected at
  # serialization time, not by a second model.
  module Cham
    class Error < Ceradoc::Error; end
    class ParseError < Error; end

    autoload :Model, "#{__dir__}/cham/model"
    autoload :MarkupProfile, "#{__dir__}/cham/markup_profile"
    autoload :Parser, "#{__dir__}/cham/parser"
    autoload :MarkerScanner, "#{__dir__}/cham/marker_scanner"
    autoload :Serializer, "#{__dir__}/cham/serializer"
    autoload :Validator, "#{__dir__}/cham/validator"
    autoload :Transform, "#{__dir__}/cham/transform"
    autoload :Resolver, "#{__dir__}/cham/resolver"

    class << self
      def parse(text, representation: nil, markup_profile: nil, **)
        Parser.new(representation: representation,
                   markup_profile: markup_profile).parse(text)
      end

      def parse_file(path, representation: nil, markup_profile: nil, **)
        parse(File.read(path),
              representation: representation || representation_for_path(path),
              markup_profile: markup_profile)
      end

      def parse_to_core(text, representation: nil, markup_profile: nil, **)
        Transform::ToCoreModel.transform(
          parse(text, representation: representation, markup_profile: markup_profile)
        )
      end

      def parse_file_to_core(path, content = nil, **)
        parse_to_core(content || File.read(path),
                      representation: representation_for_path(path), **)
      end

      def representation_for_path(path)
        path.to_s.downcase.end_with?('.cham.adoc') ? 'adoc' : 'markdown'
      end

      def serialize(model, representation: nil, **)
        Serializer.new(representation: representation).serialize(model)
      end

      def handles_model?(model)
        model.is_a?(Ceradoc::Cham::Model::Document)
      end

      def to_core(model)
        Transform::ToCoreModel.transform(model)
      end

      def from_core_model(core)
        Transform::FromCoreModel.transform(core)
      end

      def validate(model)
        Validator.validate(model)
      end

      # Explicit book/part/layer/lexicon/registry resolution pass.
      def resolve(document, **)
        Resolver.resolve(document, **)
      end

      def preserves_unresolved_includes?
        false
      end
    end
  end
end

# Declarative registration read by Ceradoc::Context (see FormatCatalog).
module Ceradoc
  module Cham
    FORMAT_REGISTRATION = {
      name: :cham,
      aliases: %w[cham].freeze,
      extensions: %w[.cham .cham.md .cham.adoc].freeze
    }.freeze
  end
end
