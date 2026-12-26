# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Serializer for Markdown Document models.
    #
    # Two equivalent entry points:
    #
    #   # Build a configured runner (preferred for non-default options)
    #   Serializer.build(:gfm) do |config|
    #     config.admonition_style = :container
    #     config.suppress_comments = false
    #   end.call(element)
    #
    #   # One-shot with overrides
    #   Serializer.call(element, markdown_flavor: :vitepress)
    #
    # The legacy `serialize(element, options = {})` class method is kept
    # as a thin alias for `call` so existing callers don't break.
    class Serializer
      autoload :Builder, "#{__dir__}/serializer/builder"
      autoload :Escaping, "#{__dir__}/serializer/escaping"
      autoload :Config, "#{__dir__}/serializer/config"
      autoload :Context, "#{__dir__}/serializer/context"
      autoload :ElementSerializer, "#{__dir__}/serializer/element_serializer"
      autoload :Flavor, "#{__dir__}/serializer/flavor"
      autoload :Registrations, "#{__dir__}/serializer/registrations"
      autoload :Registry, "#{__dir__}/serializer/registry"
      autoload :Runner, "#{__dir__}/serializer/runner"

      module Serializers
        autoload :Abbreviation, "#{__dir__}/serializer/serializers/abbreviation"
        autoload :Admonition, "#{__dir__}/serializer/serializers/admonition"
        autoload :AttributeList, "#{__dir__}/serializer/serializers/attribute_list"
        autoload :Blockquote, "#{__dir__}/serializer/serializers/blockquote"
        autoload :Code, "#{__dir__}/serializer/serializers/code"
        autoload :CodeBlock, "#{__dir__}/serializer/serializers/code_block"
        autoload :Comment, "#{__dir__}/serializer/serializers/comment"
        autoload :CrossReference, "#{__dir__}/serializer/serializers/cross_reference"
        autoload :Citation, "#{__dir__}/serializer/serializers/citation"
        autoload :DefinitionList, "#{__dir__}/serializer/serializers/definition_list"
        autoload :Document, "#{__dir__}/serializer/serializers/document"
        autoload :Emphasis, "#{__dir__}/serializer/serializers/emphasis"
        autoload :ExampleBlock, "#{__dir__}/serializer/serializers/example_block"
        autoload :Extension, "#{__dir__}/serializer/serializers/extension"
        autoload :ExtensionBlock, "#{__dir__}/serializer/serializers/extension_block"
        autoload :Footnote, "#{__dir__}/serializer/serializers/footnote"
        autoload :FootnoteReference, "#{__dir__}/serializer/serializers/footnote_reference"
        autoload :HardLineBreak, "#{__dir__}/serializer/serializers/hard_line_break"
        autoload :Heading, "#{__dir__}/serializer/serializers/heading"
        autoload :Highlight, "#{__dir__}/serializer/serializers/highlight"
        autoload :HorizontalRule, "#{__dir__}/serializer/serializers/horizontal_rule"
        autoload :Image, "#{__dir__}/serializer/serializers/image"
        autoload :Include, "#{__dir__}/serializer/serializers/include"
        autoload :Embed, "#{__dir__}/serializer/serializers/embed"
        autoload :Link, "#{__dir__}/serializer/serializers/link"
        autoload :List, "#{__dir__}/serializer/serializers/list"
        autoload :Literal, "#{__dir__}/serializer/serializers/literal"
        autoload :Math, "#{__dir__}/serializer/serializers/math"
        autoload :OpenBlock, "#{__dir__}/serializer/serializers/open_block"
        autoload :Paragraph, "#{__dir__}/serializer/serializers/paragraph"
        autoload :Pass, "#{__dir__}/serializer/serializers/pass"
        autoload :Sidebar, "#{__dir__}/serializer/serializers/sidebar"
        autoload :Strikethrough, "#{__dir__}/serializer/serializers/strikethrough"
        autoload :Strong, "#{__dir__}/serializer/serializers/strong"
        autoload :Subscript, "#{__dir__}/serializer/serializers/subscript"
        autoload :Superscript, "#{__dir__}/serializer/serializers/superscript"
        autoload :Table, "#{__dir__}/serializer/serializers/table"
        autoload :Text, "#{__dir__}/serializer/serializers/text"
        autoload :Underline, "#{__dir__}/serializer/serializers/underline"
        autoload :Verse, "#{__dir__}/serializer/serializers/verse"
      end

      module Strategies
        module Admonition
          autoload :Base, "#{__dir__}/serializer/strategies/admonition/base"
          autoload :Container, "#{__dir__}/serializer/strategies/admonition/container"
          autoload :GfmAlert, "#{__dir__}/serializer/strategies/admonition/gfm_alert"
          autoload :Github, "#{__dir__}/serializer/strategies/admonition/github"
          autoload :Html, "#{__dir__}/serializer/strategies/admonition/html"
          autoload :Registry, "#{__dir__}/serializer/strategies/admonition/registry"
        end

        module Autolink
          autoload :Angle, "#{__dir__}/serializer/strategies/autolink/angle"
          autoload :Bare, "#{__dir__}/serializer/strategies/autolink/bare"
          autoload :Base, "#{__dir__}/serializer/strategies/autolink/base"
          autoload :None, "#{__dir__}/serializer/strategies/autolink/none"
          autoload :Registry, "#{__dir__}/serializer/strategies/autolink/registry"
        end

        module DefinitionList
          autoload :Base, "#{__dir__}/serializer/strategies/definition_list/base"
          autoload :Flat, "#{__dir__}/serializer/strategies/definition_list/flat"
          autoload :NestedHtml, "#{__dir__}/serializer/strategies/definition_list/nested_html"
          autoload :Registry, "#{__dir__}/serializer/strategies/definition_list/registry"
        end
      end

      class << self
        def build(flavor = Flavor::DEFAULT_FLAVOR, &block)
          builder = Builder.new(flavor)
          block&.call(builder)
          builder.runner
        end

        def call(element, **options)
          flavor = options.delete(:markdown_flavor) || options.delete(:flavor) || Flavor::DEFAULT_FLAVOR
          Builder.new(flavor).apply(options).call(element)
        end

        def serialize(element, options = {})
          call(element, **options)
        end

        def new(*)
          raise NoMethodError,
                'Ceradoc::Markdown::Serializer is no longer instantiable. ' \
                'Use Serializer.build(:gfm) or Serializer.call(element).'
        end
      end
    end
  end
end
