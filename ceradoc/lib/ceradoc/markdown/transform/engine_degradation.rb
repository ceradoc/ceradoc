# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Transform
      # PINNED-ENGINE DEGRADATION — temporary, and tracked by the engine pin.
      #
      # The ceradoc-rs revision this gem pins (see the `rev` in
      # ceradoc/ext/ceradoc_native/Cargo.toml) does not know
      # CoreModel::CitationElement (#615). Handed one, the Markdown port
      # passes the unknown node straight through into the Markdown model,
      # and the native serializer then raises on it — conversion fails
      # outright.
      #
      # Until the pin moves past a revision that maps the node, this lane
      # degrades a citation to the cross-reference it CAN express — the
      # hyperlinked form the hub produced before the typed node existed
      # (`[key](#key)`). The reference stays reachable; only the citation
      # semantics are lost, and they are lost loudly here rather than
      # silently inside the engine.
      #
      # The degradation is deliberately lossy: CrossReferenceElement cannot
      # carry a locator, prefix or suffix, so a degraded citation drops
      # them. LaTeX is unaffected — its lane never crosses the engine, so
      # `\cite{key}` still round-trips as `\cite{key}`.
      #
      # DELETE this module and its two call sites — {FromCoreModel.transform}
      # and Ceradoc::Markdown.serialize — once the pinned engine maps
      # CitationElement. Each lane owns its own degradation because each
      # lane's engine port is an independent capability.
      module EngineDegradation
        module_function

        # The same tree with every node this lane's engine port cannot
        # express replaced. +root+ is never mutated: the rewrite is
        # copy-on-write, so a tree serialized to LaTeX after this still
        # carries its citations.
        def apply(root)
          rewrite(root)
        end

        def rewrite(node)
          return cross_reference_for(node) if node.is_a?(Ceradoc::CoreModel::CitationElement)
          return node unless node.is_a?(Ceradoc::CoreModel::Base)

          overrides = {}
          node.class.attributes.each do |name, attr|
            next unless model_typed?(attr)

            value = node.public_send(name)
            rewritten = rewrite_value(value)
            overrides[name] = rewritten unless rewritten.equal?(value)
          end
          rebuild(node, overrides)
        end

        def rewrite_value(value)
          case value
          when Array
            rewritten = value.map { |item| rewrite_value(item) }
            unchanged?(rewritten, value) ? value : rewritten
          when Ceradoc::CoreModel::Base then rewrite(value)
          else value
          end
        end

        # A citation degrades to the cross-reference naming its keys — the
        # exact shape the hub produced before #615, so the hyperlink form is
        # unchanged from the previous release.
        def cross_reference_for(citation)
          keys = Array(citation.keys).join(',')
          Ceradoc::CoreModel::CrossReferenceElement.new(target: keys, content: keys)
        end

        # Only model-typed attributes can hold a citation. Reading
        # non-model attributes is skipped on purpose: +edges+ derives and
        # caches itself on read (CoreModel::EdgeCarrier), and this walk is
        # a read.
        def model_typed?(attr)
          type = attr.type
          type.is_a?(Class) && type <= Ceradoc::CoreModel::Base
        end

        def rebuild(node, overrides)
          return node if overrides.empty?

          node.dup.tap do |copy|
            overrides.each { |name, value| copy.public_send("#{name}=", value) }
          end
        end

        def unchanged?(rewritten, original)
          rewritten.each_with_index.all? { |item, index| item.equal?(original[index]) }
        end
      end
    end
  end
end
