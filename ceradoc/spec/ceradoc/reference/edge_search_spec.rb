# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/reference'

RSpec.describe Ceradoc::Reference::EdgeSearch do
  def edge_for(node)
    described_class.edges_for(node).first
  end

  describe '.edges_for (cross-references)' do
    it 'parses bareword targets as anchors' do
      node = Ceradoc::CoreModel::CrossReferenceElement.new(target: 'sec-b', id: 'x1')
      address = edge_for(node).address
      expect(address.scheme).to eq('anchor')
      expect(address.target).to eq('sec-b')
    end

    it 'parses uppercase bareword targets as anchors (in-document by definition)' do
      node = Ceradoc::CoreModel::CrossReferenceElement.new(target: 'SEC-2', id: 'x1')
      expect(edge_for(node).address.scheme).to eq('anchor')
    end

    it 'parses document#fragment targets as paths' do
      node = Ceradoc::CoreModel::CrossReferenceElement.new(target: 'doc.adoc#sec-3', id: 'x1')
      address = edge_for(node).address
      expect(address.scheme).to eq('path')
      expect(address.target).to eq('doc.adoc')
      expect(address.fragment).to eq('sec-3')
    end

    it 'leaves the label nil when no text was authored' do
      node = Ceradoc::CoreModel::CrossReferenceElement.new(target: 'sec-b', id: 'xref-9')
      expect(edge_for(node).label).to be_nil
    end

    it 'uses the authored text as label when present' do
      node = Ceradoc::CoreModel::CrossReferenceElement.new(
        target: 'sec-b', id: 'xref-9', content: 'Section B'
      )
      expect(edge_for(node).label).to eq('Section B')
    end
  end

  describe '.edges_for (images)' do
    it 'parses a bare filename as a path' do
      node = Ceradoc::CoreModel::Image.new(src: 'foo.png', alt: 'x', id: 'i1')
      expect(edge_for(node).address.scheme).to eq('path')
    end

    it 'parses a relative path as a path' do
      node = Ceradoc::CoreModel::Image.new(src: 'images/foo.png', alt: 'x', id: 'i1')
      address = edge_for(node).address
      expect(address.scheme).to eq('path')
      expect(address.target).to eq('images/foo.png')
    end

    it 'parses an absolute URL as a url' do
      node = Ceradoc::CoreModel::Image.new(src: 'https://example.com/x.png', alt: 'x', id: 'i1')
      expect(edge_for(node).address.scheme).to eq('url')
    end
  end

  describe '.edges_for (citations)' do
    it 'cites the bibliography entry the first key names' do
      node = Ceradoc::CoreModel::CitationElement.new(keys: %w[ISO712 ISO713], id: 'c1')
      edge = edge_for(node)

      expect(edge.kind).to eq('citation')
      expect(edge.address.scheme).to eq('anchor')
      expect(edge.address.target).to eq('ISO712')
    end

    it 'carries the locator as the address fragment' do
      node = Ceradoc::CoreModel::CitationElement.new(keys: ['ISO712'], locator: 'p. 3')
      expect(edge_for(node).address.fragment).to eq('p. 3')
    end

    it 'extracts no edge for a citation with no keys' do
      expect(described_class.edges_for(Ceradoc::CoreModel::CitationElement.new)).to eq([])
    end
  end

  describe '.edges_for (links)' do
    it 'parses URL targets as urls' do
      node = Ceradoc::CoreModel::LinkElement.new(target: 'https://example.com', id: 'l1')
      expect(edge_for(node).address.scheme).to eq('url')
    end
  end

  describe '.edges_for (includes)' do
    it 'parses adoc-looking targets as paths, not urls' do
      node = Ceradoc::CoreModel::Include.new(target: 'httpx.adoc')
      address = edge_for(node).address
      expect(address.scheme).to eq('path')
      expect(address.target).to eq('httpx.adoc')
    end

    it 'parses http URLs as urls' do
      node = Ceradoc::CoreModel::Include.new(target: 'https://example.com/shared.adoc')
      expect(edge_for(node).address.scheme).to eq('url')
    end

    it 'parses relative targets as paths' do
      node = Ceradoc::CoreModel::Include.new(target: '../shared/common.adoc')
      address = edge_for(node).address
      expect(address.scheme).to eq('path')
      expect(address.target).to eq('../shared/common.adoc')
    end

    it 'carries the canonical typed IncludeOptions losslessly' do
      options = Ceradoc::CoreModel::IncludeOptions.from_hash(
        { 'tags' => '*', 'leveloffset' => '+2' }
      )
      node = Ceradoc::CoreModel::Include.new(target: 'a.adoc', options: options)
      edge = edge_for(node)
      expect(edge.options.include_options).to be(options)
      expect(edge.options.include_options.tags_wildcard).to be(true)
      expect(edge.options.include_options.leveloffset.delta).to eq(2)
    end
  end

  describe '.edges_for (footnotes)' do
    it 'anchors the edge at the target, falling back to the id' do
      node = Ceradoc::CoreModel::FootnoteElement.new(id: 'fn-1')
      expect(edge_for(node).address.target).to eq('fn-1')
    end

    it 'extracts no edge for an anonymous footnote' do
      node = Ceradoc::CoreModel::FootnoteElement.new(content: 'inline note')
      expect(described_class.edges_for(node)).to eq([])
    end
  end

  describe '.each_edge' do
    it 'walks nested children once and yields parent and edge' do
      doc = Ceradoc::CoreModel::DocumentElement.new(
        id: 'doc', title: 'Doc',
        children: [
          Ceradoc::CoreModel::ParagraphBlock.new(
            content: 'x',
            children: [
              Ceradoc::CoreModel::CrossReferenceElement.new(target: 'a', id: 'x1'),
              Ceradoc::CoreModel::Image.new(src: 'p.png', alt: nil, id: 'i1')
            ]
          )
        ]
      )
      pairs = described_class.each_edge(doc).to_a
      expect(pairs.size).to eq(2)
      expect(pairs.map { |_parent, edge| edge.kind }).to eq(%w[navigation image_ref])
    end
  end
end
