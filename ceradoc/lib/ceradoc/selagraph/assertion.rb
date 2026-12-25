# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The result of one `assert` statement. A failure names the assertion —
    # the statement's canonical source text.
    class Assertion
      attr_reader :source, :value

      def initialize(source:, passed:, value: nil)
        @source = source.to_s
        @passed = passed
        @value = value
        freeze
      end

      def passed?
        @passed
      end

      def failure?
        !@passed
      end

      # The failure message names the assertion; nil when it passed.
      def message
        return nil if @passed

        "assertion failed: #{@source}"
      end

      def ==(other)
        other.is_a?(Assertion) && @source == other.source && @passed == other.passed?
      end
      alias eql? ==

      def hash
        [@source, @passed].hash
      end
    end
  end
end
