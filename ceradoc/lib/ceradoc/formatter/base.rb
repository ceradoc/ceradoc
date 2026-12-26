# frozen_string_literal: true

module Ceradoc
  module Formatter
    # Shared backend of the per-format formatters (#671).
    #
    # A subclass declares ONE thing — its format module — and inherits the
    # canonicalization pipeline plus the layout policy:
    #
    #   call(text)    = format(parse(text))
    #   format(model) = layout(serialize(model))
    #
    # Both entry points exist as instance methods (a formatter instance is
    # cheap and per-call state lives in the instance, so a formatter is safe
    # to use from any number of threads/Ractors) and as class-level
    # conveniences that allocate one.
    #
    # == The layout policy
    #
    # Serialization already fixes attribute order, marker choice and table
    # widths, so the layout layer owns exactly the two things no serializer
    # can express without lying about its model:
    #
    # 1. a run of blank lines between blocks becomes ONE blank line;
    # 2. the file ends with exactly one newline and no trailing blanks.
    #
    # Blank runs INSIDE a verbatim region are the author's content, not
    # layout, so they ride through untouched. What counts as verbatim is the
    # format's own declaration ({#advance_fence} and {#blank_run_verbatim?})
    # — a Markdown fence, a LaTeX verbatim environment, a Selagraph delimiter
    # run, an RST indented block. Keeping that knowledge in one overridable
    # pair per format is what lets the shared policy stay both stable and
    # meaning-preserving.
    #
    # Both policy rules are idempotent, which is what makes `fmt` a fixed
    # point: applying them to already-canonical text changes nothing.
    class Base
      class << self
        # Source text -> canonical text.
        #
        # @param text [String]
        # @return [String]
        def call(text)
          new.call(text)
        end

        # Format model -> canonical text.
        #
        # @param model [Object] the FORMAT model
        # @return [String]
        def format(model)
          new.format(model)
        end
      end

      # @param text [String] source text
      # @return [String] canonical text
      def call(text)
        format(format_module.parse(text))
      end

      # @param model [Object] the FORMAT model
      # @return [String] canonical text
      def format(model)
        layout(format_module.serialize(model))
      end

      private

      # ---- the format's declarations ----

      def format_module
        raise NotImplementedError,
              "#{self.class} must declare its format module (override format_module)"
      end

      # True while the lines being read sit inside a delimited verbatim
      # region. Override together with {#advance_fence}.
      def fence_open?
        false
      end

      # Consume +line+ and update the verbatim-region state. The shared
      # policy calls this for every non-blank line it emits.
      def advance_fence(line)
        line
      end

      # Whether the blank run between +previous+ and +following+ is content
      # rather than layout. Formats whose verbatim regions have no delimiter
      # (an indented RST literal block, an indented Markdown code block)
      # inherit the neighbour test below.
      def blank_run_verbatim?(previous, following)
        fence_open? || indented?(previous) || indented?(following)
      end

      def indented?(line)
        first = line.to_s[0]
        [' ', "\t"].include?(first)
      end

      # ---- the shared layout policy ----

      def layout(text)
        ensure_trailing_newline(normalize_blank_runs(text))
      end

      # One blank line between blocks, none at the head or the tail; runs
      # inside verbatim regions ride through as written.
      def normalize_blank_runs(text)
        out = []
        pending = []

        text.each_line do |line|
          if blank?(line)
            pending << line unless out.empty?
            next
          end

          emit_blank_run(out, pending, line)
          pending = []
          out << line
          advance_fence(line)
        end

        # Trailing blank lines are layout — unless the file ends inside an
        # unterminated verbatim region, where they are its content.
        out.concat(pending) if fence_open?
        out.join
      end

      # Emits a pending blank run: verbatim when it is content, exactly one
      # blank line when it is layout.
      def emit_blank_run(out, pending, following)
        return if pending.empty?

        if blank_run_verbatim?(out.last, following)
          out.concat(pending)
        else
          out << "\n"
        end
      end

      def blank?(line)
        line.strip.empty?
      end

      # A trailing newline, never a trailing blank line. A plain scan, not a
      # regex (CodeQL rb/polynomial-redos models /\n+\z/ as polynomial).
      def ensure_trailing_newline(text)
        return text if text.empty?
        return text if text.end_with?("\n")

        "#{text}\n"
      end
    end
  end
end
