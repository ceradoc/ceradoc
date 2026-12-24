# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module CoreModel
    # Typed vertex of the CoreModel information graph. Identity, source
    # provenance and native CoreModel kind are explicit; relationships live
    # on the graph as typed Reference::Edge values.
    class InformationNode < Lutaml::Model::Serializable
      attribute :node_id, :string
      attribute :parent_id, :string
      attribute :kind, :string
      attribute :address, :string
      attribute :source_format, :string
      attribute :source_document, :string
      attribute :source_line, :integer
      attribute :content_id, :string
    end

    # Information-node graph view over a CoreModel tree/document. The tree
    # remains the ordered containment projection; cross-node relationships
    # are first-class typed edges (include/embed/xref/citation/link/image/
    # footnote) and can be traversed independently of serialization.
    class InformationGraph < Lutaml::Model::Serializable
      attribute :nodes, InformationNode, collection: true
      attribute :edges, Ceradoc::Reference::Edge, collection: true

      class << self
        def from_document(document, source_format: nil, source_document: nil)
          Builder.new(source_format: source_format,
                      source_document: source_document).build(document)
        end
      end

      def node(node_id)
        Array(nodes).find { |item| item.node_id == node_id.to_s }
      end

      def outgoing(node_id)
        id = node_id.to_s
        Array(edges).select { |edge| edge.source_id.to_s == id }
      end

      def incoming(node_id)
        id = node_id.to_s
        Array(edges).select { |edge| edge.address&.target.to_s == id }
      end

      def neighbors(node_id)
        outgoing(node_id).filter_map { |edge| node(edge.address&.target) }
      end

      def each_node(&)
        Array(nodes).each(&)
      end

      # Nodes whose native CoreModel kind matches +kind+ (demodulized
      # class name, e.g. "Include", "SectionElement").
      def nodes_of_kind(kind)
        Array(nodes).select { |item| item.kind.to_s == kind.to_s }
      end

      # First node with the given id or address.
      def find(node_id)
        Array(nodes).find do |item|
          item.node_id.to_s == node_id.to_s || item.address.to_s == node_id.to_s
        end
      end

      def edges_of_kind(kind)
        Array(edges).select { |edge| edge.kind.to_s == kind.to_s }
      end

      def edges_to(node_id)
        id = node_id.to_s
        Array(edges).select do |edge|
          edge.address&.target.to_s == id || edge.address&.target.to_s.split('#').first == id
        end
      end

      # Resolve one graph edge through a Reference catalog.
      def resolve_edge(edge, catalog:, ambiguous: :disambiguate, missing: :warn)
        Ceradoc::Reference::Resolver::Catalog.new(
          catalog: catalog, ambiguous: ambiguous, missing: missing
        ).resolve(edge)
      end

      # Builds a graph from a CoreModel tree without mutating it. Edge source
      # IDs are the graph node IDs (the CoreModel id when present, otherwise
      # a deterministic path-derived identity).
      class Builder
        def initialize(source_format: nil, source_document: nil)
          @source_format = source_format&.to_s
          @source_document = source_document&.to_s
          @nodes = []
          @edges = []
          @seen = {}.compare_by_identity
        end

        def build(document)
          walk(document, parent_id: nil, path: '0')
          InformationGraph.new(nodes: @nodes, edges: @edges)
        end

        private

        def walk(node, parent_id:, path:)
          return unless node.is_a?(CoreModel::Base)
          return if @seen[node]

          @seen[node] = true
          node_id = node.id.to_s.empty? ? path : node.id.to_s
          @nodes << InformationNode.new(
            node_id: node_id,
            parent_id: parent_id,
            kind: CoreModel.demodulized_name(node.class),
            address: node.id.to_s.empty? ? nil : node.id,
            source_format: @source_format,
            source_document: @source_document,
            source_line: node.source_line,
            content_id: node.id
          )

          if node.is_a?(CoreModel::EdgeCarrier)
            Array(node.edges).each do |edge|
              @edges << normalized_edge(edge, node_id)
            end
          end

          child_slots(node).each_with_index do |(slot, value), slot_index|
            Array(value).each_with_index do |child, child_index|
              next unless child.is_a?(CoreModel::Base)

              walk(child, parent_id: node_id,
                          path: "#{path}/#{slot}/#{slot_index}-#{child_index}")
            end
          end
        end

        def child_slots(node)
          slots = []
          node.class.attributes.each_key do |name|
            next if %i[type id title source_line metadata_entries edges].include?(name)

            value = node.public_send(name)
            if value.is_a?(Array) && value.any?(CoreModel::Base)
              slots << [name, value]
            elsif value.is_a?(CoreModel::Base)
              slots << [name, value]
            end
          end
          slots
        end

        def normalized_edge(edge, node_id)
          return edge unless edge.source_id.to_s.empty?

          copy = edge.dup
          copy.source_id = node_id
          copy
        end
      end
    end
  end
end
