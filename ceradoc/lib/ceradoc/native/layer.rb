# frozen_string_literal: true

module Ceradoc
  module Native
    # One materialization layer: everything {Materializer} needs to lift a
    # format's wire JSON into a typed model tree, and nothing else.
    #
    # A Layer is the resolved form of a format's frozen
    # +NATIVE_LAYER_REGISTRATION+ declaration, built by {LayerCatalog}. It
    # is frozen, and a built-in layer's members are shareable read-only
    # content — a model class, the format's frozen wire-discriminator
    # table, the hook modules that rewrite the wire — so the layers
    # {LayerCatalog} publishes from the main Ractor are readable by a
    # worker without touching main-Ractor state.
    #
    # The hook contract is two optional steps, each a list of modules so a
    # format composes its own without the shared materializer knowing:
    #
    # * +normalize(raw)+ — rewrites the parsed wire tree before lutaml
    #   loads it; returns the (possibly new) tree.
    # * +restore(model, raw, layer)+ — fixes up the loaded model tree from
    #   the original wire; returns the (possibly new) model. +layer+ is
    #   this Layer, giving the hook {#materialize} for wire subtrees the
    #   generated loader cannot reach.
    class Layer
      # @return [String] the name callers address this layer by ('adoc')
      attr_reader :name
      # @return [String] the wire key a node names its model class in
      #   ('model' on a format wire, 'type' on the CoreModel hub)
      attr_reader :discriminator
      # @return [Class] the model class loaded when a payload names no
      #   known node class — this layer's document root
      attr_reader :root
      # @return [Hash] wire discriminator value -> model class, or its name
      attr_reader :nodes
      # @return [Array<Module>] hooks rewriting the raw wire before loading
      attr_reader :normalizers
      # @return [Array<Module>] hooks fixing up the loaded model tree
      attr_reader :restorers

      # Every constant named in a declaration may be given as a String so
      # the declaration stays pure data and the constant loads lazily on
      # the Ractor that resolves it.
      def initialize(name:, root:, discriminator:, nodes: nil, normalizers: [], restorers: [])
        @name = name.to_s.freeze
        @discriminator = discriminator.to_s.freeze
        @root = resolve(root)
        @nodes = resolve(nodes) || {}.freeze
        @normalizers = Array(normalizers).map { |hook| resolve(hook) }.freeze
        @restorers = Array(restorers).map { |hook| resolve(hook) }.freeze
        freeze
      end

      # The model class +raw+ declares itself to be, or nil when it names
      # none or one this layer does not know.
      def node_class(raw)
        return nil unless raw.is_a?(Hash)

        klass = nodes[raw[discriminator]]
        return klass if klass.is_a?(Class)
        return Object.const_get(klass) if klass.is_a?(String)

        nil
      rescue NameError
        nil
      end

      # The class +raw+ loads as: the node class it declares, otherwise
      # this layer's document root.
      def root_class(raw)
        node_class(raw) || root
      end

      # Rewrite the parsed wire tree through this layer's normalizers.
      def normalize(raw)
        normalizers.reduce(raw) { |value, hook| hook.normalize(value) }
      end

      # Fix up the loaded model tree through this layer's restorers.
      def restore(model, raw)
        restorers.reduce(model) { |value, hook| hook.restore(value, raw, self) }
      end

      # Load one raw node of this layer as a model object — the service a
      # restore hook uses for wire fields the generated loader cannot reach.
      def materialize(raw)
        Materializer.materialize_node(self, raw)
      end

      private

      def resolve(value)
        value.is_a?(String) ? Object.const_get(value) : value
      end
    end
  end
end
