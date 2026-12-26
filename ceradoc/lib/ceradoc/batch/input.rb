# frozen_string_literal: true

module Ceradoc
  class Batch
    # One unit of batch work: a document to convert, given as a file
    # path or as text, with an optional source-format override and
    # per-input conversion options (the keyword options
    # {Context#convert} / {Context#convert_file} take).
    #
    # A frozen value object. The batch sends an Input to a worker Ractor
    # as is, so +options+ is made shareable (deep-frozen) up front; an
    # Input whose options a Ractor cannot receive (a Proc, an IO) is
    # still valid, and {Batch#convert_all} converts it on the caller
    # Ractor instead of dispatching it.
    #
    # @example
    #   Ceradoc::Batch::Input.new(path: 'docs/readme.md')
    #   Ceradoc::Batch::Input.new(text: "# Title\n", format: :markdown, options: { toc: true })
    class Input
      # @return [String, nil] file to read; exactly one of path/text
      attr_reader :path
      # @return [String, nil] document content
      attr_reader :text
      # @return [Symbol, nil] source-format override for this input
      attr_reader :format
      # @return [Hash] conversion options, deep-frozen
      attr_reader :options

      # @param path [String, nil] file to read
      # @param text [String, nil] document content
      # @param format [Symbol, String, nil] source-format override
      # @param options [Hash] keyword options for the conversion
      # @raise [ArgumentError] unless exactly one of path/text is given
      def initialize(path: nil, text: nil, format: nil, options: {})
        raise ArgumentError, 'exactly one of path or text is required' if path.nil? == text.nil?

        @path = path && -path.to_s
        @text = text && -text.to_s
        @format = format&.to_sym
        @options = shareable_options(options.to_h)
        freeze
      end

      # Coerce a batch entry to an Input: an {Input} passes through, a
      # +String+ is a path, a +Hash+ carries the constructor keywords
      # (string keys are symbolized, as loaded from a YAML manifest).
      #
      # @param value [Input, String, Hash] the entry
      # @return [Input]
      # @raise [ArgumentError] for any other type
      def self.coerce(value)
        case value
        when Input then value
        when String then new(path: value)
        when Hash then new(**value.transform_keys(&:to_sym))
        else raise ArgumentError, "cannot coerce #{value.class} to Ceradoc::Batch::Input"
        end
      end

      # The anchor diagnostics name this input by: its path, or the
      # first line of its text.
      #
      # @return [String]
      def anchor
        path || text.lines.first&.strip.to_s
      end

      private

      def shareable_options(options)
        copy = options.dup
        shareable = RactorSupport.shareable_copy(copy)
        (shareable || copy).freeze
      end
    end
  end
end
