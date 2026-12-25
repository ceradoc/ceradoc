# frozen_string_literal: true

module Ceradoc
  module Rst
    module Serializer
      # Per-element serializers. Adding a construct = adding a serializer
      # class plus one registry line (OCP); the table is frozen so no
      # consumer can mutate dispatch at runtime.
      module Serializers
        autoload :Document, "#{__dir__}/serializers/document"
        autoload :Title, "#{__dir__}/serializers/section"
        autoload :Section, "#{__dir__}/serializers/section"
        autoload :Paragraph, "#{__dir__}/serializers/text"
        autoload :Transition, "#{__dir__}/serializers/text"
        autoload :Comment, "#{__dir__}/serializers/text"
        autoload :BlockQuote, "#{__dir__}/serializers/text"
        autoload :LiteralBlock, "#{__dir__}/serializers/text"
        autoload :DoctestBlock, "#{__dir__}/serializers/text"
        autoload :RawBlock, "#{__dir__}/serializers/text"
        autoload :BulletList, "#{__dir__}/serializers/list"
        autoload :EnumeratedList, "#{__dir__}/serializers/list"
        autoload :ListItem, "#{__dir__}/serializers/list"
        autoload :DefinitionList, "#{__dir__}/serializers/definition_list"
        autoload :DefinitionTerm, "#{__dir__}/serializers/definition_list"
        autoload :Definition, "#{__dir__}/serializers/definition_list"
        autoload :FieldList, "#{__dir__}/serializers/field_list"
        autoload :Field, "#{__dir__}/serializers/field_list"
        autoload :LineBlock, "#{__dir__}/serializers/line_block"
        autoload :LineBlockLine, "#{__dir__}/serializers/line_block"
        autoload :Directive, "#{__dir__}/serializers/directive"
        autoload :DirectiveOption, "#{__dir__}/serializers/directive"
        autoload :Footnote, "#{__dir__}/serializers/explicit"
        autoload :Citation, "#{__dir__}/serializers/explicit"
        autoload :SubstitutionDefinition, "#{__dir__}/serializers/explicit"
        autoload :Target, "#{__dir__}/serializers/explicit"
        autoload :GridTable, "#{__dir__}/serializers/table"
        autoload :SimpleTable, "#{__dir__}/serializers/table"
        autoload :Text, "#{__dir__}/serializers/inline"
        autoload :Emphasis, "#{__dir__}/serializers/inline"
        autoload :Strong, "#{__dir__}/serializers/inline"
        autoload :Literal, "#{__dir__}/serializers/inline"
        autoload :InterpretedText, "#{__dir__}/serializers/inline"
        autoload :Reference, "#{__dir__}/serializers/inline"
        autoload :FootnoteReference, "#{__dir__}/serializers/inline"
        autoload :CitationReference, "#{__dir__}/serializers/inline"
        autoload :SubstitutionReference, "#{__dir__}/serializers/inline"
        autoload :InlineTarget, "#{__dir__}/serializers/inline"

        M = Ceradoc::Rst::Model

        # Model class -> serializer class. TableRow/TableCell are absent on
        # purpose: a table renders its own cells, so reaching one standalone
        # is a bug and must raise.
        REGISTRY = {
          M::Document => Document,
          M::Title => Title,
          M::Section => Section,
          M::Paragraph => Paragraph,
          M::Transition => Transition,
          M::Comment => Comment,
          M::BlockQuote => BlockQuote,
          M::LiteralBlock => LiteralBlock,
          M::DoctestBlock => DoctestBlock,
          M::RawBlock => RawBlock,
          M::BulletList => BulletList,
          M::EnumeratedList => EnumeratedList,
          M::ListItem => ListItem,
          M::DefinitionList => DefinitionList,
          M::DefinitionTerm => DefinitionTerm,
          M::Definition => Definition,
          M::FieldList => FieldList,
          M::Field => Field,
          M::LineBlock => LineBlock,
          M::LineBlockLine => LineBlockLine,
          M::Directive => Directive,
          M::DirectiveOption => DirectiveOption,
          M::Footnote => Footnote,
          M::Citation => Citation,
          M::SubstitutionDefinition => SubstitutionDefinition,
          M::Target => Target,
          M::Table => GridTable,
          M::GridTable => GridTable,
          M::SimpleTable => SimpleTable,
          M::Text => Text,
          M::Emphasis => Emphasis,
          M::Strong => Strong,
          M::Literal => Literal,
          M::InterpretedText => InterpretedText,
          M::Reference => Reference,
          M::FootnoteReference => FootnoteReference,
          M::CitationReference => CitationReference,
          M::SubstitutionReference => SubstitutionReference,
          M::InlineTarget => InlineTarget
        }.freeze

        class << self
          # @param node [Ceradoc::Rst::Model::Base]
          # @return [Ceradoc::Rst::Serializer::Base]
          def serializer_for(node)
            klass = REGISTRY[node.class]
            raise ArgumentError, "no RST serializer for #{node.class}" unless klass

            klass.new
          end
        end
      end
    end
  end
end
