# frozen_string_literal: true

module Ceradoc
  module Formatter
    # Canonical Markdown formatter (#671).
    #
    # The serializer owns marker choice, list indentation and table widths;
    # this layer adds the shared blank-line policy. A blank run rides
    # through verbatim inside a fenced code block (``` or ~~~) or beside an
    # indented code block, because there the blanks are the block's content.
    #
    # A blank run beside a LIST ITEM is content too, and not only layout:
    # this parser reads one blank line between items as a tight list and a
    # run of them as a loose one, so collapsing the run would change the
    # model. Declaring that here keeps {Base}'s policy meaning-preserving
    # for every format.
    class Markdown < Base
      FENCE_CHARACTERS = %w[` ~].freeze
      FENCE_MINIMUM = 3
      INDENT_MAXIMUM = 3
      BULLET_CHARACTERS = %w[- * +].freeze
      DIGITS = %w[0 1 2 3 4 5 6 7 8 9].freeze

      private

      def format_module
        Ceradoc::Markdown
      end

      def blank_run_verbatim?(previous, following)
        super || list_item_line?(previous) || list_item_line?(following)
      end

      def fence_open?
        !@fence.nil?
      end

      # A same-character scan rather than a regex: linear, and stricter — a
      # mixed run is not a fence.
      def advance_fence(line)
        fence = fence_run(line)
        return line if fence.nil?

        if @fence
          close_fence(fence)
        elsif fence[:length] >= FENCE_MINIMUM
          @fence = fence
        end
        line
      end

      # Close only on a bare run of the same character, at least as long as
      # the opener (CommonMark): an info string marks an opener.
      def close_fence(fence)
        return unless fence[:character] == @fence[:character]
        return unless fence[:length] >= @fence[:length]
        return unless fence[:info].empty?

        @fence = nil
      end

      # The fence run of +line+ — character, run length and the text after
      # it — or nil when the line is not a fence. Four spaces of indentation
      # is an indented code block, not a fence.
      def fence_run(line)
        index = 0
        index += 1 while index < line.length && line[index] == ' '
        return nil if index > INDENT_MAXIMUM

        character = line[index]
        return nil unless FENCE_CHARACTERS.include?(character)

        length = 0
        length += 1 while line[index + length] == character
        return nil unless length.positive?

        { character: character, length: length, info: line[(index + length)..].to_s.strip }
      end

      # Whether +line+ opens a list item — a bullet (`- `, `* `, `+ `) or an
      # ordered marker (`1. `, `1) `) after any indentation.
      def list_item_line?(line)
        text = line.to_s
        index = 0
        index += 1 while [' ', "\t"].include?(text[index])

        marker = text[index]
        return true if BULLET_CHARACTERS.include?(marker) && text[index + 1] == ' '

        ordered_marker?(text, index)
      end

      def ordered_marker?(text, index)
        digits = 0
        digits += 1 while DIGITS.include?(text[index + digits])
        return false unless digits.positive?

        %w[. )].include?(text[index + digits]) && text[index + digits + 1] == ' '
      end
    end
  end
end
