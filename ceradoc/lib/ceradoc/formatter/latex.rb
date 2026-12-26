# frozen_string_literal: true

module Ceradoc
  module Formatter
    # Canonical LaTeX formatter (#671).
    #
    # The layout policy matters more here than for the other three formats:
    # the LaTeX serializer emits the blank lines the parsed body carried, so
    # without this layer `serialize(parse(serialize(parse(x))))` is not a
    # fixed point (a float's body accumulates whitespace lines). Squeezing
    # runs outside verbatim environments is what makes `fmt` stable.
    #
    # Blank lines inside a verbatim environment are the author's content and
    # ride through untouched.
    class Latex < Base
      OPEN_PREFIX = '\\begin{'
      CLOSE_PREFIX = '\\end{'
      # Environments whose body is typeset verbatim.
      VERBATIM_ENVIRONMENTS = %w[
        verbatim Verbatim verbatim* Verbatim* lstlisting minted alltt
        comment
      ].freeze

      private

      def format_module
        Ceradoc::Latex
      end

      def fence_open?
        !@environment.nil?
      end

      # LaTeX has no indentation-sensitive verbatim regions, so a blank run
      # is content only inside a verbatim environment.
      def blank_run_verbatim?(_previous, _following)
        fence_open?
      end

      def advance_fence(line)
        stripped = line.strip
        @environment = if @environment
                         opened(stripped, CLOSE_PREFIX) == @environment ? nil : @environment
                       else
                         opened(stripped, OPEN_PREFIX) || @environment
                       end
        line
      end

      # The verbatim environment +stripped+ opens (or closes), nil otherwise.
      def opened(stripped, prefix)
        return nil unless stripped.start_with?(prefix)

        name = stripped[prefix.length..].to_s.split('}', 2).first
        name if VERBATIM_ENVIRONMENTS.include?(name)
      end
    end
  end
end
