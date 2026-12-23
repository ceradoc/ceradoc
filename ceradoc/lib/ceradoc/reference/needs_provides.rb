# frozen_string_literal: true

require 'lutaml/model'

module Ceradoc
  module Reference
    # Document-level needs/provides view over a CoreModel tree, keyed by
    # node id. The computation lives in the native engine so every
    # runtime produces the same view; this class materializes it as
    # typed Lutaml models.
    class NeedsProvides < Lutaml::Model::Serializable
      attribute :nodes, NeedsProvidesEntry, collection: true

      attr_accessor :document

      key_value do
        map 'nodes', to: :nodes
      end

      class << self
        def from_document(document)
          json = Ceradoc::Native.needs_provides(document.to_json)
          from_json(json).tap { |view| view.document = document }
        end

        def for_node(node)
          json = Ceradoc::Native.node_needs_provides(node.to_json)
          NeedsProvidesEntry.from_json(json)
        end

        def node_needs(node)
          for_node(node).needs || Needs.new
        end

        def node_provides(node)
          for_node(node).provides || Provides.new
        end
      end

      def [](node_id)
        Array(nodes).find { |entry| entry.id == node_id.to_s }
      end

      def each(&)
        Array(nodes).each(&)
      end

      # Resolve every need of +node_id+ against the supplied catalog (or
      # the document's own local catalog) through the existing
      # Resolver::Catalog.
      def resolve(node_id, catalog: nil, resolver: nil)
        entry = self[node_id]
        return [] unless entry

        resolver ||= Resolver::Catalog.new(
          catalog: catalog || Catalog::Local.from_doc(document)
        )
        need_edges(node_id, entry.needs).map { |edge| resolver.resolve(edge) }
      end

      private

      def need_edges(node_id, needs)
        return [] unless needs

        anchors = Array(needs.anchors).map do |target|
          Edge.build(
            kind: :navigation,
            address: Address.parse(target, hint: :anchor),
            source_id: node_id
          )
        end
        bib = Array(needs.bib).map do |need|
          address = Address.parse(need.id, hint: :anchor)
          address.fragment = need.clause unless need.clause.nil? || need.clause.empty?
          Edge.build(kind: :citation, address: address, source_id: node_id)
        end
        anchors + bib
      end
    end
  end
end
