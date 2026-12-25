# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # A diagnostic raised by evaluation: an unresolved path, an expression
    # that does not parse, an unknown type, function or module, a rule that
    # hit the recursion bound, a section that does not conform to its
    # declared type. Evaluation never fails silently — an empty result is
    # always paired with one of these.
    class Diagnostic
      CODES = %i[unresolved_path unknown_function unknown_type unknown_module
                 expression_error rule_depth_exceeded schema_violation].freeze

      attr_reader :code, :message, :path

      def initialize(code:, message:, path: nil)
        raise ArgumentError, "unknown diagnostic code: #{code.inspect}" unless CODES.include?(code)

        @code = code
        @message = message
        @path = path
        freeze
      end

      def ==(other)
        other.is_a?(Diagnostic) && @code == other.code && @message == other.message
      end
      alias eql? ==

      def hash
        [@code, @message].hash
      end

      def to_s
        "#{@code}: #{@message}"
      end
    end
  end
end
