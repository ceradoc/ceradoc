# frozen_string_literal: true

module Ceradoc
  module Native
    # The static catalog of built-in materialization layers: which module
    # declares each layer and how to reach its declaration. This table is
    # read-only and shared by every Ractor; nothing here is mutated at load
    # time. A format declares its layer in a frozen
    # +NATIVE_LAYER_REGISTRATION+ constant, exactly as it declares
    # +FORMAT_REGISTRATION+ for {FormatCatalog}.
    #
    # Resolving a declaration means reading a format module and its wire
    # discriminator table, which only the main Ractor may autoload. So the
    # built-in layers are resolved once on the main Ractor and published as
    # a frozen map ({seal!}, called from the require-time boot in
    # lib/ceradoc.rb); a worker then reads that snapshot and never has to
    # load a format itself. Runtime registrations — a third-party format
    # adding its own layer, or a process replacing a built-in one — are a
    # per-Ractor overlay ({RactorSupport.fetch}) over that snapshot, so no
    # mutable state is shared between Ractors.
    module LayerCatalog
      # Built-in layer name -> autoload chain under Ceradoc.
      LAYER_LOADERS = {
        adoc: %i[AsciiDoc].freeze,
        md: %i[Markdown].freeze,
        core: %i[CoreModel].freeze,
        latex: %i[Latex].freeze,
        selagraph: %i[Selagraph].freeze,
        rst: %i[Rst].freeze
      }.freeze

      # Layer name -> Layer, populated on the main Ractor and frozen by
      # {seal!} so every Ractor can read it as shareable content.
      BUILTIN = {} # rubocop:disable Style/MutableConstant -- frozen by seal!

      STATE_KEY = :native_layer_catalog
      private_constant :STATE_KEY

      class << self
        # Resolve every declared built-in layer on the main Ractor and
        # freeze the published map. Called from lib/ceradoc.rb once all
        # format modules are loaded.
        def seal!
          return unless RactorSupport.main_ractor?
          return if BUILTIN.frozen?

          LAYER_LOADERS.each_key { |name| BUILTIN[name.to_s] = build(name) }
          BUILTIN.freeze
          nil
        end

        # The {Layer} registered as +layer+ in this Ractor: the runtime
        # overlay first, then the published built-in map.
        #
        # @raise [ArgumentError] when no such layer is declared
        def fetch(layer)
          name = layer.to_s
          overlay = entries
          return overlay[name] if overlay.key?(name)

          built_in = BUILTIN[name] || build_builtin(name)
          return built_in if built_in

          raise ArgumentError, "unknown materializer layer #{layer.inspect}"
        end

        # Register a materialization layer for this Ractor only. Takes the
        # same declaration a built-in format publishes, so a third-party
        # format gets the same shape as a built-in one:
        #
        #   Ceradoc::Native::LayerCatalog.register(
        #     :mine, root: MyFormat::Document, discriminator: 'model',
        #            nodes: MyFormat::TYPE_TO_CLASS,
        #            normalizers: [MyFormat::NativeLayer]
        #   )
        #
        # @param layer [Symbol, String] the layer name
        # @param declaration [Hash] the {Layer} constructor keywords
        # @return [Layer]
        def register(layer, **declaration)
          entries[layer.to_s] = Layer.new(name: layer, **declaration)
        end

        # Remove a runtime registration. A built-in layer stays published:
        # it is shared read-only content, not operating state.
        def unregister(layer)
          entries.delete(layer.to_s)
        end

        # Every layer name this Ractor can materialize.
        def registered_layers
          (BUILTIN.keys + entries.keys).uniq
        end

        private

        # Read +name+'s declaration from its format module. Only the main
        # Ractor may do this: a worker cannot autoload a format, and the
        # built-in map is already sealed by the time one runs.
        def build_builtin(name)
          return unless RactorSupport.main_ractor? && !BUILTIN.frozen?

          loader = LAYER_LOADERS[name.to_sym]
          return nil unless loader

          BUILTIN[name] = build(name)
        end

        def build(name)
          format_module = LAYER_LOADERS.fetch(name.to_sym).reduce(Ceradoc) do |mod, const|
            mod.const_get(const)
          end
          Layer.new(**format_module.const_get(:NATIVE_LAYER_REGISTRATION))
        end

        # Runtime registrations for this Ractor.
        def entries
          RactorSupport.fetch(STATE_KEY) { {} }
        end
      end
    end
  end
end
