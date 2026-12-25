# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The result algebra of an expression: a node, a list, a scalar — or the
    # empty result an unresolved path yields. Values are immutable.
    #
    # `types` and `modules` are namespace handles the evaluator steps
    # through (`types.available`, `modules.loaded`); they never leave the
    # evaluator as a result.
    class Value
      KINDS = %i[empty node list scalar types modules].freeze

      attr_reader :kind, :data

      def initialize(kind, data = nil)
        raise ArgumentError, "unknown value kind: #{kind.inspect}" unless KINDS.include?(kind)

        @kind = kind
        @data = data
        freeze
      end

      class << self
        def empty
          EMPTY
        end

        def node(node)
          new(:node, node)
        end

        def list(items)
          new(:list, Array(items))
        end

        def scalar(data)
          new(:scalar, data)
        end

        def namespace(kind)
          new(kind)
        end

        # Lift a Ruby value read off a model node into the algebra.
        def lift(value)
          case value
          when nil then empty
          when Model::Base then node(value)
          when Array then list(value.map { |item| lift(item) })
          else scalar(value)
          end
        end
      end

      EMPTY = new(:empty)

      def empty?
        @kind == :empty || (@kind == :list && @data.empty?)
      end

      def node?
        @kind == :node
      end

      def list?
        @kind == :list
      end

      def scalar?
        @kind == :scalar
      end

      # The value as a list of values: a list is its items, a node or scalar
      # is a one-item list, the empty value is no items.
      def to_list
        case @kind
        when :list then @data
        when :empty then []
        else [self]
        end
      end

      # Whether the value holds truth in an `assert` or a `where` predicate.
      def truthy?
        case @kind
        when :empty then false
        when :list then !@data.empty?
        when :scalar then !(@data.nil? || @data == false)
        else true
        end
      end

      def to_s
        case @kind
        when :empty then ''
        when :scalar then @data.to_s
        when :node then node_text(@data)
        when :list then @data.map(&:to_s).join(', ')
        else ''
        end
      end

      def ==(other)
        other.is_a?(Value) && @kind == other.kind && @data == other.data
      end
      alias eql? ==

      def hash
        [@kind, @data].hash
      end

      def inspect
        "#<Ceradoc::Selagraph::Value #{@kind} #{@data.inspect}>"
      end

      private

      def node_text(node)
        case node
        when Model::Section then node.title || node.declared_title || 'section'
        when Model::Paragraph, Model::ListItem then node.text.to_s
        when Model::Definition then node.definition.to_s
        else node.class.attributes.key?(:text) ? node.text.to_s : node.model_type.to_s
        end
      end
    end
  end
end
