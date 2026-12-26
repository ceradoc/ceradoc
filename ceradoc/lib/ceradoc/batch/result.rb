# frozen_string_literal: true

module Ceradoc
  class Batch
    # The outcome of converting one {Input}: the output and elapsed
    # time on success, the error and an error diagnostic on failure.
    # Failures are data — a batch never raises out of a single input.
    #
    # A frozen value object; +diagnostics+ are {Lint::Diagnostic}
    # instances so they feed the same channels (text, JSON, SARIF, LSP)
    # as every other finding.
    class Result
      # The diagnostic code of a conversion failure.
      FAILURE_CODE = 'BATCH001'
      FAILURE_CHANNEL = 'batch'
      private_constant :FAILURE_CHANNEL

      # @return [Batch::Input] the input this result belongs to
      attr_reader :input
      # @return [String, nil] converted document, nil on failure
      attr_reader :output
      # @return [Array<Lint::Diagnostic>] findings of this conversion
      attr_reader :diagnostics
      # @return [Float] wall-clock seconds of the conversion attempt
      attr_reader :duration
      # @return [String, nil] "#{error class}: #{message}", nil on success
      attr_reader :error

      # @param input [Batch::Input] the converted input
      # @param output [String, nil] converted document
      # @param diagnostics [Array<Lint::Diagnostic>] findings
      # @param duration [Float] seconds
      # @param error [String, nil] failure description
      def initialize(input:, output: nil, diagnostics: [], duration: 0.0, error: nil)
        @input = input
        @output = output
        @diagnostics = diagnostics.dup.freeze
        @duration = duration
        @error = error
        freeze
      end

      # @return [Boolean] true when the conversion produced an output
      def ok? = error.nil?

      # Run one conversion attempt and record its outcome. The block
      # converts +input+; a raised StandardError becomes the result's
      # +error+ and an error diagnostic instead of propagating.
      #
      # @param input [Batch::Input] the input being converted
      # @return [Result]
      def self.record(input)
        started = monotonic
        output = yield
        new(input: input, output: output, duration: monotonic - started)
      rescue StandardError => e
        new(input: input, duration: monotonic - started,
            error: "#{e.class}: #{e.message}", diagnostics: [failure(input, e)])
      end

      # @param input [Batch::Input] the input that failed
      # @param error [StandardError] the raised error
      # @return [Lint::Diagnostic] the failure as a finding
      def self.failure(input, error)
        Lint::Diagnostic.new(
          code: FAILURE_CODE, anchor: input.anchor, severity: 'error',
          message: error.message, channel: FAILURE_CHANNEL
        )
      end

      def self.monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      private_class_method :monotonic
    end
  end
end
