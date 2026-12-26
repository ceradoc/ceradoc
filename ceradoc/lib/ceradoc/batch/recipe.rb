# frozen_string_literal: true

module Ceradoc
  class Batch
    # The shareable snapshot of the caller's {Context} a worker Ractor
    # rebuilds its own Context from — the enclosure architecture: no
    # operating state crosses a Ractor boundary, so the worker gets a
    # frozen copy of what it needs and builds everything else from the
    # global read-only content (the built-in format catalog).
    #
    # The recipe also carries the batch lane: the source and target
    # format and the batch-wide conversion options, which an input's own
    # options override.
    #
    # A Context is replicable only when everything it holds can reach a
    # worker: hooks are Procs bound to the caller Ractor, and a format
    # registered outside the built-in catalog is a Module whose methods
    # a non-main Ractor cannot call. {build} returns nil for such a
    # Context, and {Batch#convert_all} runs the batch sequentially on
    # the caller's Context — the results stay identical, only the
    # parallelism is given up.
    class Recipe
      # @return [Hash] the configuration options a worker Context is built with,
      #   deep-frozen (see Configurable::Configuration.new)
      attr_reader :config_options
      # @return [Symbol] the batch source format
      attr_reader :from
      # @return [Symbol] the batch target format
      attr_reader :to
      # @return [Hash] batch-wide conversion options, deep-frozen
      attr_reader :options

      # @param from [Symbol, nil] batch source format; nil detects per path
      # @param to [Symbol] batch target format
      # @param config_options [Hash] configuration options for the worker's Context
      # @param options [Hash] batch-wide conversion options
      def initialize(from:, to:, config_options: {}, options: {})
        @config_options = config_options.freeze
        @from = from
        @to = to
        @options = options.freeze
        freeze
      end

      # Snapshot +context+ for a worker, or nil when the Context holds
      # state a worker cannot receive.
      #
      # @param context [Ceradoc::Context] the caller's Context
      # @param from [Symbol, nil] batch source format
      # @param to [Symbol] batch target format
      # @param options [Hash] batch-wide conversion options
      # @return [Recipe, nil]
      def self.build(context, from:, to:, options: {})
        return nil unless replicable?(context)

        config_options = RactorSupport.shareable_copy(context.config.to_h)
        options = RactorSupport.shareable_copy(options.dup)
        return nil unless config_options && options

        new(config_options: config_options, from: from, to: to, options: options)
      end

      # Whether every piece of +context+ operating state can reach a
      # worker Ractor: no hooks (Procs bound to the caller), and no
      # format outside the built-in catalog the worker loads itself.
      #
      # @param context [Ceradoc::Context]
      # @return [Boolean]
      def self.replicable?(context)
        return false unless context.hooks.list.empty?

        (context.registered_formats - FormatCatalog::FORMAT_LOADERS.keys).empty?
      end
    end
  end
end
