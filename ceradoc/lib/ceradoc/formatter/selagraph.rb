# frozen_string_literal: true

module Ceradoc
  module Formatter
    # Canonical Selagraph formatter (#671).
    #
    # Selagraph's delimited blocks (`--`, `++++`, `_____`, `====`, `~~~~`)
    # carry their body line-verbatim, so a blank run inside one is content
    # and rides through untouched. Everywhere else the shared layout policy
    # collapses runs to one blank line and normalizes the trailing newline.
    #
    # A delimiter line is 2+ repetitions of ONE delimiter character and
    # nothing else — the grammar's own opening rule.
    class Selagraph < Base
      DELIMITER_CHARACTERS = %w[- + _ = ~].freeze
      DELIMITER_MINIMUM = 2

      private

      def format_module
        Ceradoc::Selagraph
      end

      def fence_open?
        !@delimiter.nil?
      end

      def advance_fence(line)
        delimiter = delimiter_line(line)
        return line if delimiter.nil?

        @delimiter = @delimiter == delimiter ? nil : (@delimiter || delimiter)
        line
      end

      # The delimiter line's character when +line+ is a bare run of one
      # delimiter character (2+ repetitions), nil otherwise.
      def delimiter_line(line)
        stripped = line.strip
        return nil if stripped.length < DELIMITER_MINIMUM

        character = stripped[0]
        return nil unless DELIMITER_CHARACTERS.include?(character)
        return nil unless stripped.each_char.all?(character)

        character
      end
    end
  end
end
