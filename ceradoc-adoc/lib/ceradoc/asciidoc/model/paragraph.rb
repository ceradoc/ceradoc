# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Paragraph block element.
      #
      # Represents a paragraph of text in an AsciiDoc document. Paragraphs can
      # contain mixed content including text, inline formatting, and other elements.
      #
      # @!attribute [r] id
      #   @return [String, nil] Optional identifier for the paragraph
      # @!attribute [r] content
      #   @return [Array<String, TextElement>] Paragraph content (can be text or TextElement objects)
      # @!attribute [r] title
      #   @return [String, nil] Optional title for the paragraph
      # @!attribute [r] attributes
      #   @return [AttributeList] Additional paragraph attributes (style, position, etc.)
      # @!attribute [r] tdsinglepara
      #   @return [Boolean] Special table cell paragraph flag
      #
      # @example Create a simple paragraph
      #   para = Ceradoc::AsciiDoc::Model::Paragraph.new("Hello World")
      #   para.to_adoc # => "Hello World"
      #
      # @example Create a paragraph with attributes
      #   para = Ceradoc::AsciiDoc::Model::Paragraph.new(
      #     "Note: This is important",
      #     attributes: Ceradoc::AsciiDoc::Model::Ceradoc::AsciiDoc::Model::AttributeList.new(["NOTE"])
      #   )
      #
      class Paragraph < Attached
        include Ceradoc::AsciiDoc::Model::Anchorable
        include AdocBlock

        # Declared mapping (SSOT stage 4, #388): the generic Declared
        # block strategy renders it; the per-element class retired. The
        # trailing-newline contract is the :paragraph spacing policy.
        adoc_block lines: [
          { field: :title, format: '.%s', render: :child, when: :present },
          { field: :anchor, render: :anchor, newline: false },
          { field: :attributes, render: :adoc, when: :present, unless_single_line: true },
          { field: :content, render: :content }
        ], spacing: :paragraph, single_line: :tdsinglepara

        attribute :id, :string
        # NOTE: Content uses polymorphic collection supporting both String and TextElement
        # types via lutaml-model's polymorphic attribute feature.
        attribute :content,
                  Lutaml::Model::Serializable,
                  collection: true,
                  initialize_empty: true,
                  polymorphic: [
                    # :string,
                    Lutaml::Model::Type::String,
                    Ceradoc::AsciiDoc::Model::TextElement
                  ]
        attribute :title, :string
        attribute :attributes, Ceradoc::AsciiDoc::Model::AttributeList, default: lambda {
          Ceradoc::AsciiDoc::Model::AttributeList.new
        }
        attribute :tdsinglepara, :boolean, default: -> { false }
        # Trailing newlines after paragraph for exact round-trip preservation
        # nil = use default "\n\n" spacing (semantic mode)
        # string = exact trailing newlines from original (exact mode)
        attribute :trailing_newlines, :string, default: nil
      end
    end
  end
end
