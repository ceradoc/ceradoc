# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The immutable evaluation context: an explicit stack of frames, one
    # per lexical level — document → module → section → block → annotation.
    #
    # `this` is the node of the innermost frame, `parent` the node outside
    # it, `root`/`doc` the document at the bottom of the stack. Name
    # resolution is lexical: innermost frame outward, never dynamic. Every
    # operation that changes the stack returns a new Context; an existing
    # context is never mutated, so a context may be shared freely across
    # evaluation paths.
    class Context
      # One frame: the kind of level it is, the node the level is for and
      # the lexical names bound at that level (loop variables, module
      # scope names).
      class Frame
        attr_reader :kind, :node, :bindings

        def initialize(kind:, node:, bindings: {})
          @kind = kind
          @node = node
          @bindings = bindings
          freeze
        end

        def with_bindings(bindings)
          Frame.new(kind: kind, node: node, bindings: bindings)
        end
      end

      # The frame kind a node occupies in the stack. Every block-level node
      # that is not a module, section or annotation is a `block` frame.
      def self.kind_of(node)
        case node
        when Model::Document then :document
        when Model::ModuleDeclaration then :module
        when Model::Section then :section
        when Model::ReviewAnnotation then :annotation
        else :block
        end
      end

      def self.for_document(document)
        new([Frame.new(kind: :document, node: document)])
      end

      attr_reader :frames

      def initialize(frames)
        @frames = Array(frames).freeze
        freeze
      end

      def depth
        @frames.size
      end

      def kinds
        @frames.map(&:kind)
      end

      # The node of the innermost frame — the `this` axis.
      def this
        @frames.last&.node
      end

      # The node outside the innermost frame — the `parent` axis.
      def parent
        @frames[-2]&.node
      end

      # The document at the bottom of the stack — the `root` and `doc` axes.
      def doc
        @frames.first&.node
      end

      # Push a frame for +node+; the kind follows from the node class.
      def push(node)
        Context.new(@frames + [Frame.new(kind: self.class.kind_of(node), node: node)])
      end

      # The context outside the innermost frame: the stack with its top
      # frame dropped.
      def parent_context
        return self if @frames.size <= 1

        Context.new(@frames[0...-1])
      end

      # Push an explicit module frame carrying a lexical scope.
      def push_module(node, scope = {})
        Context.new(@frames + [Frame.new(kind: :module, node: node, bindings: scope)])
      end

      # Bind +name+ at the innermost frame, returning a new Context.
      def bind(name, value)
        return self if @frames.empty?

        inner = @frames.last
        bindings = inner.bindings.merge(name.to_s => value).freeze
        Context.new(@frames[0...-1] + [inner.with_bindings(bindings)])
      end

      # Lexical name resolution: innermost frame outward. Returns nil when
      # no frame binds the name — the evaluator then tries the node
      # attributes and the document queries, never anything dynamic.
      def lookup(name)
        key = name.to_s
        @frames.reverse_each do |frame|
          return frame.bindings[key] if frame.bindings.key?(key)
        end
        nil
      end

      def bound?(name)
        key = name.to_s
        @frames.any? { |frame| frame.bindings.key?(key) }
      end

      def ==(other)
        other.is_a?(Context) && @frames == other.frames
      end
      alias eql? ==

      def hash
        @frames.hash
      end
    end
  end
end
