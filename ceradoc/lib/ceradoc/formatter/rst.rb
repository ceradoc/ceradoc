# frozen_string_literal: true

module Ceradoc
  module Formatter
    # Canonical reStructuredText formatter (#671).
    #
    # RST's verbatim regions are delimited by INDENTATION, not by a fence:
    # a literal block (`::`), a directive body, a comment block. So this
    # formatter declares no fence at all and inherits the neighbour test
    # from {Base#blank_run_verbatim?} — a blank run touching an indented
    # line is content and rides through as written; every other run is
    # layout and collapses to one blank line.
    #
    # Title underline LENGTH — the canonical form re-derives each underline
    # from the title it sits under — is the serializer's job, so a short
    # underline is fixed by formatting, not reported as a lint.
    class Rst < Base
      private

      def format_module
        Ceradoc::Rst
      end
    end
  end
end
