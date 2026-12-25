# frozen_string_literal: true

module Ceradoc
  module CoreModel
    # Generic inline formatting element
    #
    # Typed subclasses (BoldElement, ItalicElement, etc.) express their
    # format identity via the class hierarchy — the class IS the format type.
    # Generic InlineElement instances use the format_type attribute for typing.
    class InlineElement < Base
      # Heterogeneous mixed content — see structural_element.rb for the
      # polymorphic_class marker contract (issue #384).
      attribute :children, Base, collection: true, polymorphic_class: true

      include ChildrenContent

      def self.format_type
        nil
      end

      def self.format_type_class(type)
        FORMAT_TYPE_CLASS_MAP[type] || InlineElement
      end

      def resolve_format_type
        self.class.format_type || format_type
      end

      # Return a duplicate of this element with its content replaced.
      # Used by InlineContent.strip_edges (and other edge-cleanup
      # callers) so that mutations never leak through the public API.
      def with_content(new_content)
        dup.tap { |copy| copy.content = new_content }
      end

      # Polymorphic classification used by LinkRewriter::Visitor. Returns
      # :link / :xref when this node carries a rewrite-able target, nil
      # otherwise. Generic InlineElement instances defer to their
      # resolved format_type; typed subclasses override with a literal.
      # Keeps the visitor free of class-keyed case/when (OCP).
      def link_kind
        case resolve_format_type
        when 'link' then :link
        when 'xref' then :xref
        end
      end

      attribute :format_type, :string
      attribute :content, :string
      # Heterogeneous inline nesting (Bold/Link/… mix) — polymorphic
      # marker contract in structural_element.rb (issue #384).
      attribute :nested_elements, InlineElement, collection: true, polymorphic_class: true
      attribute :target, :string
      attribute :stem_type, :string
      # Emphasis marker spelling recorded by formats that know it
      # (AsciiDoc constrained `*x*` vs unconstrained `**x**`). nil =
      # unknown — serializers fall back to flank inference.
      attribute :constraint, :string

      private

      def comparable_attributes
        %i[format_type content nested_elements stem_type constraint]
      end
    end

    # Typed InlineElement subclasses

    class BoldElement < InlineElement
      def self.format_type
        'bold'
      end
    end

    class ItalicElement < InlineElement
      def self.format_type
        'italic'
      end
    end

    class MonospaceElement < InlineElement
      def self.format_type
        'monospace'
      end
    end

    class UnderlineElement < InlineElement
      def self.format_type
        'underline'
      end
    end

    class StrikethroughElement < InlineElement
      def self.format_type
        'strikethrough'
      end
    end

    class SubscriptElement < InlineElement
      def self.format_type
        'subscript'
      end
    end

    class SuperscriptElement < InlineElement
      def self.format_type
        'superscript'
      end
    end

    class HighlightElement < InlineElement
      def self.format_type
        'highlight'
      end
    end

    class LinkElement < InlineElement
      prepend Ceradoc::CoreModel::EdgeCarrier
      attribute :edges, Reference::Edge, collection: true

      def self.format_type
        'link'
      end

      def link_kind
        :link
      end

      # Flat text carries both the visible label and the target so
      # text-extraction contexts (conformance flatten, docx runs) keep
      # the destination that raw-string paragraphs used to include.
      def flat_text
        "#{content}#{target}"
      end

      # Display text carries the label only — the parsers' `content`
      # attribute records the visible text, never the destination.
      def display_text
        content.to_s
      end

      # The hyperlink Edge this link declares. The address scheme is
      # inferred from the target shape (url / path / anchor).
      def derive_edge
        return if target.nil? || target.empty?

        address = parse_edge_address(target)
        return if address.nil?

        Ceradoc::Reference::Edge.build(
          kind: :link,
          address: address,
          source_id: id,
          label: content
        )
      end
    end

    class CrossReferenceElement < InlineElement
      prepend Ceradoc::CoreModel::EdgeCarrier
      attribute :edges, Reference::Edge, collection: true
      attribute :reference_args, ReferenceArg, collection: true

      def self.format_type
        'xref'
      end

      def link_kind
        :xref
      end

      # The Edge this reference declares. Bare targets are
      # document-internal anchors (AsciiDoc xref semantics); only an
      # explicit "document#fragment" shape or a URL leaves the document.
      # Named reference arguments (`clause=3.1`) make it a citation edge
      # whose clause locator is carried on Address#fragment.
      def derive_edge
        return if target.nil? || target.empty?

        address = parse_edge_address(
          target, hint: Ceradoc::Reference::Address.xref_hint(target)
        )
        return if address.nil?

        args = Array(reference_args)
        if args.empty?
          return Ceradoc::Reference::Edge.build(
            kind: :navigation,
            address: address,
            source_id: id,
            label: content
          )
        end

        address.fragment = locator_from(args)
        Ceradoc::Reference::Edge.build(
          kind: :citation,
          address: address,
          source_id: id,
          label: content
        )
      end

      private

      def locator_from(args)
        clause = args.find { |arg| arg.name == 'clause' }
        (clause || args.first).value
      end
    end

    # Inline bibliographic citation — a reference to one or more entries of
    # a bibliography, distinct from a cross-reference.
    #
    # A cross-reference points at a place in a document; a citation points
    # at a bibliographic entry. Collapsing the two loses the citation
    # semantics on the way through the hub: LaTeX `\cite{key}` came back
    # out of CoreModel as `\ref{key}` because CoreModel had no typed
    # citation inline for it to land on (#615).
    #
    # The node carries the citation, not its rendering — a renderer
    # resolves +keys+ against the document's {Bibliography} and paints
    # whatever the citation style calls for.
    #
    # @!attribute [r] keys
    #   @return [Array<String>] The cited bibliography entry keys
    #     (e.g. `["ISO712", "ISO713"]`)
    #
    # @!attribute [r] locator
    #   @return [String, nil] Location inside the cited entry ("p. 3",
    #     "clause 2") — the LaTeX `\cite[p.~3]{key}` optional argument
    #
    # @!attribute [r] prefix
    #   @return [String, nil] Author text that precedes the citation ("see")
    #
    # @!attribute [r] suffix
    #   @return [String, nil] Author text that follows the citation
    #
    # @example A citation of two entries with a locator
    #   Ceradoc::CoreModel::CitationElement.new(
    #     keys: %w[ISO712 ISO713],
    #     locator: 'p. 3'
    #   )
    class CitationElement < InlineElement
      prepend Ceradoc::CoreModel::EdgeCarrier
      attribute :edges, Reference::Edge, collection: true

      attribute :keys, :string, collection: true
      attribute :locator, :string
      attribute :prefix, :string
      attribute :suffix, :string

      def self.format_type
        'citation'
      end

      # The citation Edge this node declares. A citation is never a
      # navigation edge: it points at a bibliography entry, not at a place
      # inside the text. The locator narrows the entry and rides on
      # Address#fragment (the locality convention of
      # Reference::Edge::CitationOptions).
      #
      # CoreModel::EdgeCarrier declares one Edge per carrier node, so a
      # multi-key citation declares the Edge of its first key; the full key
      # list stays on +keys+ for consumers that need every cited entry.
      def derive_edge
        edge_for(Array(keys).first)
      end

      private

      def edge_for(key)
        return if key.nil? || key.to_s.empty?

        address = parse_edge_address(key.to_s, hint: :anchor)
        return if address.nil?

        address.fragment = locator unless locator.to_s.empty?
        Ceradoc::Reference::Edge.build(
          kind: :citation,
          address: address,
          source_id: id,
          label: key
        )
      end

      def comparable_attributes
        %i[keys locator prefix suffix]
      end
    end

    class StemElement < InlineElement
      def self.format_type
        'stem'
      end
    end

    class FootnoteElement < InlineElement
      prepend Ceradoc::CoreModel::EdgeCarrier
      attribute :edges, Reference::Edge, collection: true

      def self.format_type
        'footnote'
      end

      # The footnote-reference Edge. The target anchors into the
      # document's footnote catalog; the node's id is both the fallback
      # anchor and the source of the reference. An anonymous footnote
      # with neither declares no edge: an anchor address with an empty
      # target is not a reference and does not survive serialization
      # (`""` is dropped from the wire and reloads as nil).
      def derive_edge
        anchor = target
        anchor = id if anchor.nil? || anchor.empty?
        return if anchor.nil? || anchor.empty?

        Ceradoc::Reference::Edge.build(
          kind: :footnote_ref,
          address: Ceradoc::Reference::Address.parse(anchor, hint: :anchor),
          source_id: id,
          options: { footnote_id: id }
        )
      end
    end

    class HardLineBreakElement < InlineElement
      def self.format_type
        'hard_line_break'
      end
    end

    class TextElement < InlineElement
      def self.format_type
        'text'
      end
    end

    class SpanElement < InlineElement
      def self.format_type
        'span'
      end
    end

    class TermElement < InlineElement
      def self.format_type
        'term'
      end
    end

    class LineBreakElement < InlineElement
      def self.format_type
        'line_break'
      end
    end

    # Wire-name table: bidirectional string ↔ class index. Single source
    # of truth for serialization names and runtime dispatch. Reopened
    # onto InlineElement so the subclasses above are defined first.
    class InlineElement
      FORMAT_TYPE_CLASS_MAP = {
        'bold' => BoldElement,
        'italic' => ItalicElement,
        'monospace' => MonospaceElement,
        'underline' => UnderlineElement,
        'strikethrough' => StrikethroughElement,
        'subscript' => SubscriptElement,
        'superscript' => SuperscriptElement,
        'highlight' => HighlightElement,
        'link' => LinkElement,
        'xref' => CrossReferenceElement,
        'citation' => CitationElement,
        'stem' => StemElement,
        'footnote' => FootnoteElement,
        'hard_line_break' => HardLineBreakElement,
        'text' => TextElement,
        'span' => SpanElement,
        'term' => TermElement,
        'line_break' => LineBreakElement
      }.freeze

      FORMAT_TYPES = FORMAT_TYPE_CLASS_MAP.keys.freeze
    end
  end
end
