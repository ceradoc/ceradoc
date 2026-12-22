# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # A typed embedded snippet reference inside a CoreModel container (for
    # example a table cell). Parsing is graph-first: the reference carries
    # its source descriptor and no file I/O happens until
    # +Ceradoc.resolve_snippets+ explicitly resolves it into typed children.
    class EmbeddedContent < Block
      attribute :source, :string
      attribute :fragment, :string
      attribute :format, :string
      attribute :options, CoreModel::IncludeOptions,
                default: -> { CoreModel::IncludeOptions.new }
      attribute :raw_options, :string, default: -> { '' }

      def self.semantic_type
        :embedded_content
      end

      def source_format
        return format unless format.nil? || format.to_s.empty?

        detected = Ceradoc::FormatCatalog.detect_format(source.to_s)
        detected || :asciidoc
      end
    end
  end
end
