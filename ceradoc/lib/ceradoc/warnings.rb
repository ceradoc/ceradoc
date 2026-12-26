# frozen_string_literal: true

module Ceradoc
  # Owns the Ruby warning stream for the process.
  #
  # +Warning.warn+ is where every +Kernel#warn+ notice lands, and a
  # dependency's notices are not Ceradoc diagnostics. A lane-fallback
  # notice — "falling back to the Ruby lane" — reports which of two equally
  # correct paths produced a value, once per model instantiation. That is
  # diagnostic-grade information about a dependency's internals: a document
  # conversion that skipped a missing include and a parse that merely used
  # the slower correct path must not share a channel, and a caller who asks
  # for a silent run means silent about the second kind too.
  #
  # So a stamped dependency notice is filed at a severity and admitted or
  # demoted by Ceradoc's configured logging level ({Configurable}), instead
  # of going straight to stderr.
  #
  # Ceradoc's own notices are untouched: they carry no dependency badge, so
  # {Sink} hands them to Ruby's default writer exactly as before.
  module Warnings
    # Severity a dependency's diagnostic-grade notice is filed at.
    DIAGNOSTIC_SEVERITY = :debug

    # Badge -> severity, for dependencies whose notices Ceradoc files below
    # a warning. A dependency stamps its badge at the head of the message,
    # exactly as {Ceradoc::Logger} stamps +Ceradoc::Logger::BADGE+; only a
    # message that *starts* with the badge is routed, so a Ceradoc notice
    # that merely mentions a dependency keeps its own severity.
    DIAGNOSTIC_BADGES = {
      '[Lutaml::Model]' => DIAGNOSTIC_SEVERITY
    }.freeze

    # Admissible values of +Configurable::LoggingConfig#level+, weakest
    # first.
    SEVERITIES = { debug: 0, info: 1, warn: 2, error: 3 }.freeze

    # Per-thread (hence per-Ractor) re-entrancy guard: module-level instance
    # state would be unshareable between Ractors.
    ROUTING_KEY = :ceradoc_warnings_routing
    private_constant :ROUTING_KEY

    class << self
      # Take ownership of +Warning.warn+ for this process. Idempotent, and a
      # no-op off the main Ractor: +Warning+ is process-global state, and a
      # worker inherits the policy rather than installing its own.
      def install!
        return unless RactorSupport.main_ractor?
        return if installed?

        Warning.extend(Sink)
        nil
      end

      # Whether {Sink} already owns +Warning.warn+.
      def installed?
        Warning.singleton_class.ancestors.include?(Sink)
      end

      # The severity +message+ is filed at, or +nil+ when it is not a
      # stamped dependency notice.
      def severity_for(message)
        return unless message.is_a?(String)

        head = message.lstrip
        DIAGNOSTIC_BADGES.each do |badge, severity|
          return severity if head.start_with?(badge)
        end
        nil
      end

      # Whether the configured logging level admits +severity+.
      #
      # @raise [KeyError] when +severity+ is not a known severity
      def admit?(severity)
        SEVERITIES.fetch(configured_level) <= SEVERITIES.fetch(severity)
      end

      # Apply Ceradoc's logging policy to one notice. Returns +true+ when
      # the policy owned it — emitted at the configured level, or demoted
      # below it — and +false+ when the caller should let Ruby's default
      # writer handle it.
      def route(message)
        severity = severity_for(message)
        return false unless severity
        # A notice raised while the policy is being read (a format module
        # loading inside Context construction) must not re-enter.
        return false if Thread.current[ROUTING_KEY]

        Thread.current[ROUTING_KEY] = true
        begin
          configured_output.write(message) if admit?(severity)
        ensure
          Thread.current[ROUTING_KEY] = false
        end
        true
      rescue StandardError
        # A failed policy read never costs the caller its warning.
        false
      end

      private

      def configured_level
        Configurable.configuration.logging.level
      end

      def configured_output
        Configurable.configuration.logging.output || $stderr
      end
    end

    # The +Warning.warn+ policy {Warnings.install!} extends onto +Warning+.
    # A notice the policy does not own is passed to the default writer with
    # +super+, so Ruby's own warnings and Ceradoc's own notices behave
    # exactly as they did before.
    module Sink
      def warn(message, category: nil, **)
        return if Ceradoc::Warnings.route(message)

        super
      end
    end
  end
end
