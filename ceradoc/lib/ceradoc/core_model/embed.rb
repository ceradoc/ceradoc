# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # The document-adoption directive (metanorma `embed::`, #397): a
    # whole document embedded at the directive position — the
    # document-grain sibling of Include. Parse yields the link node;
    # adoption (header-metadata merge, top-level clause dedup) happens
    # only in the explicit resolve pass, per the two-step API.
    class Embed < Base
      prepend Ceradoc::CoreModel::EdgeCarrier
      attribute :target, :string
      attribute :options, Ceradoc::CoreModel::IncludeOptions,
                default: -> { Ceradoc::CoreModel::IncludeOptions.new }
      attribute :raw_options, :string, default: -> { '' }
      attribute :line_break, :string, default: -> { "\n" }
      attribute :edges, Reference::Edge, collection: true

      def self.semantic_type
        :embed
      end

      # The embed Edge: document-grain adoption, distinct from the
      # fragment-grain include.
      def derive_edge
        return if target.nil? || target.empty?

        address = parse_edge_address(
          target, hint: Ceradoc::Reference::Address.path_or_url_hint(target)
        )
        return if address.nil?

        Ceradoc::Reference::Edge.build(
          kind: :embed,
          address: address,
          source_id: id,
          options: { include_options: options }
        )
      end
    end
  end
end
