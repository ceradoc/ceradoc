# frozen_string_literal: true

module Ceradoc
  module Markdown
    class Serializer
      # Auto-registers all built-in element serializers into a fresh
      # Registry. Called once per Runner (cached via `default_registry`).
      #
      # Adding a new element serializer = appending one entry here. No
      # lookup code changes — Open/Closed.
      module Registrations
        SERIALIZEABLE = [
          Serializers::Document,
          Serializers::Heading,
          Serializers::Paragraph,
          Serializers::List,
          Serializers::CodeBlock,
          Serializers::Blockquote,
          Serializers::Link,
          Serializers::Image,
          Serializers::HorizontalRule,
          Serializers::Table,
          Serializers::Emphasis,
          Serializers::Text,
          Serializers::Strong,
          Serializers::Code,
          Serializers::Strikethrough,
          Serializers::Highlight,
          Serializers::Subscript,
          Serializers::Superscript,
          Serializers::Underline,
          Serializers::CrossReference,
          Serializers::Citation,
          Serializers::AttributeList,
          Serializers::Math,
          Serializers::Extension,
          Serializers::ExtensionBlock,
          Serializers::DefinitionList,
          Serializers::Footnote,
          Serializers::FootnoteReference,
          Serializers::Abbreviation,
          Serializers::Comment,
          Serializers::Admonition,
          Serializers::ExampleBlock,
          Serializers::OpenBlock,
          Serializers::Sidebar,
          Serializers::Verse,
          Serializers::Pass,
          Serializers::Literal,
          Serializers::HardLineBreak,
          Serializers::Include,
          Serializers::Embed
        ].freeze

        class << self
          # Registry is derived, stateless per-Ractor cache content: build
          # one lazily inside the Ractor that serializes. SERIALIZEABLE is
          # frozen global read-only content.
          def default_registry
            RactorSupport.fetch(:markdown_serializer_registry) do
              register_all(Registry.new)
            end
          end

          def fresh_registry
            register_all(Registry.new)
          end

          private

          def register_all(registry)
            SERIALIZEABLE.each { |klass| registry.register(klass.new) }
            registry
          end
        end
      end
    end
  end
end
