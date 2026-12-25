# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The result of evaluating a document: the derived document (a new
    # model; the input is never mutated), the diagnostics raised on the way
    # and the outcome of every `assert`.
    class EvaluationResult
      attr_reader :mode, :document, :diagnostics, :assertions, :vocabulary

      def initialize(mode:, document:, diagnostics: [], assertions: [], vocabulary: nil)
        @mode = mode
        @document = document
        @diagnostics = Array(diagnostics).freeze
        @assertions = Array(assertions).freeze
        @vocabulary = vocabulary
        freeze
      end

      def assertions_passed?
        assertion_failures.empty?
      end

      def assertion_failures
        @assertions.select(&:failure?)
      end

      def ok?
        @diagnostics.empty? && assertion_failures.empty?
      end

      def failed_assertion_messages
        assertion_failures.map(&:message)
      end
    end
  end
end
