# frozen_string_literal: true

module Ceradoc
  # The canonical formatter framework (#671, the `ceradoc fmt` backend).
  #
  # A formatter turns source text into that format's canonical spelling:
  # it parses to the FORMAT model (never CoreModel — canonicalization is a
  # per-layer property, see roundtrip/CANONICAL_FORM.md), serializes that
  # model with the format's own serializer, then applies a stable layout
  # policy on top. The serializer already owns attribute order and table
  # widths; the layout layer owns only what serialization cannot express —
  # blank-line runs and the file's trailing newline.
  #
  # One class per format, one file per class, all behind one contract:
  #
  #   Ceradoc::Formatter.for_format(:markdown).call(text)  # -> canonical String
  #   Ceradoc::Formatter::Rst.format(model)         # model -> canonical String
  #
  # The contract the CLI relies on (and the specs pin) is that formatting
  # is a FIXED POINT — `fmt(fmt(x)) == fmt(x)` — and meaning-preserving:
  # `parse(fmt(x))` is the same model as `parse(x)`.
  module Formatter
    autoload :Base, "#{__dir__}/formatter/base"
    autoload :Latex, "#{__dir__}/formatter/latex"
    autoload :Markdown, "#{__dir__}/formatter/markdown"
    autoload :Rst, "#{__dir__}/formatter/rst"
    autoload :Selagraph, "#{__dir__}/formatter/selagraph"

    # Format name -> formatter class. Values are thunks so a format that is
    # never formatted is never loaded; registration stays data, so adding a
    # format is adding a pair here plus one class file.
    FORMATTERS = {
      asciidoc: -> { Ceradoc::AsciiDoc::Formatter },
      latex: -> { Latex },
      markdown: -> { Markdown },
      rst: -> { Rst },
      selagraph: -> { Selagraph }
    }.freeze

    class << self
      # The formatter class of a format.
      #
      # @param format [Symbol, String]
      # @return [Class]
      # @raise [Ceradoc::UnsupportedFormatError] when the format has none
      def for_format(format)
        name = Ceradoc.normalize_format(format)
        thunk = FORMATTERS[name]
        unless thunk
          raise Ceradoc::UnsupportedFormatError,
                "no canonical formatter for #{name.inspect}"
        end

        thunk.call
      end

      # Canonicalize +text+ in +format+ — the one-liner the CLI and the
      # `ceradoc fmt` contract sit on.
      #
      # @param text [String] source text
      # @param format [Symbol, String] the source format
      # @return [String] canonical text
      def format(text, format:)
        for_format(format).call(text)
      end

      # The formats this framework can canonicalize.
      #
      # @return [Array<Symbol>]
      def formats
        FORMATTERS.keys
      end
    end
  end
end
