# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Typed inline citations across the engine lanes', type: :integration do
  def deep_find_all(node, klass, seen = {}.compare_by_identity, out = [])
    return out unless node.is_a?(Ceradoc::CoreModel::Base)
    return out if seen[node]

    seen[node] = true
    out << node if node.is_a?(klass)
    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each { |item| deep_find_all(item, klass, seen, out) }
    end
    out
  end

  let(:adoc_source) do
    "See cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum].\n"
  end
  let(:md_source) do
    "See cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum].\n"
  end

  def expect_citation(citation)
    expect(citation.keys).to eq(%w[a b])
    expect(citation.locator).to eq('p.~3')
    expect(citation.prefix).to eq('see')
    expect(citation.suffix).to eq('and the corrigendum')
    expect(citation.content).to eq('a,b')
    edge = citation.edge
    expect(edge.kind).to eq('citation')
    expect(edge.address.target).to eq('a')
    expect(edge.address.fragment).to eq('p.~3')
  end

  describe 'AsciiDoc' do
    it 'parses cite:[...] into the format-model citation node' do
      model = Ceradoc::AsciiDoc.parse(adoc_source)
      citations = collect_format_model(model, Ceradoc::AsciiDoc::Model::Inline::Citation)
      expect(citations.length).to eq(1)
      expect(citations.first.keys).to eq(%w[a b])
      expect(citations.first.locator).to eq('p.~3')
      expect(citations.first.prefix).to eq('see')
      expect(citations.first.suffix).to eq('and the corrigendum')
    end

    it 'parses into a CoreModel CitationElement and serializes back' do
      core = Ceradoc.parse(adoc_source, format: :asciidoc)
      citations = deep_find_all(core, Ceradoc::CoreModel::CitationElement)
      expect(citations.length).to eq(1)
      expect_citation(citations.first)
      expect(deep_find_all(core, Ceradoc::CoreModel::CrossReferenceElement)).to be_empty

      adoc = Ceradoc.serialize(core, to: :asciidoc)
      expect(adoc).to include(
        'cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum]'
      )
      expect(adoc).not_to include('<<a,b>>')
    end

    it 'round-trips the citation through the pure-Ruby serializer too' do
      model = Ceradoc::AsciiDoc.parse(adoc_source)
      expect(Ceradoc::AsciiDoc::Serializer.serialize(model))
        .to include('cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum]')
    end

    def collect_format_model(node, klass, seen = {}.compare_by_identity, out = [])
      return out unless node.is_a?(Lutaml::Model::Serializable)
      return out if seen[node]

      seen[node] = true
      out << node if node.is_a?(klass)
      node.class.attributes.each_key do |name|
        value = node.public_send(name)
        items = value.is_a?(Array) ? value : [value]
        items.each { |item| collect_format_model(item, klass, seen, out) }
      end
      out
    end
  end

  describe 'Markdown' do
    it 'parses cite:[...] into the format-model citation node' do
      model = Ceradoc::Markdown.parse(md_source)
      citations = collect_md_model(model, Ceradoc::Markdown::Citation)
      expect(citations.length).to eq(1)
      expect(citations.first.keys).to eq(%w[a b])
      expect(citations.first.locator).to eq('p.~3')
      expect(citations.first.prefix).to eq('see')
      expect(citations.first.suffix).to eq('and the corrigendum')
    end

    it 'parses into a CoreModel CitationElement and serializes back' do
      core = Ceradoc.parse(md_source, format: :markdown)
      citations = deep_find_all(core, Ceradoc::CoreModel::CitationElement)
      expect(citations.length).to eq(1)
      expect_citation(citations.first)
      expect(deep_find_all(core, Ceradoc::CoreModel::CrossReferenceElement)).to be_empty

      md = Ceradoc.serialize(core, to: :markdown)
      expect(md).to include(
        'cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum]'
      )
      expect(md).not_to include('[a,b](#a,b)')
    end

    it 'round-trips the citation through the pure-Ruby serializer too' do
      model = Ceradoc::Markdown.parse(md_source)
      expect(Ceradoc::Markdown::Serializer.serialize(model))
        .to include('cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum]')
    end

    def collect_md_model(node, klass, seen = {}.compare_by_identity, out = [])
      return out unless node.is_a?(Lutaml::Model::Serializable)
      return out if seen[node]

      seen[node] = true
      out << node if node.is_a?(klass)
      node.class.attributes.each_key do |name|
        value = node.public_send(name)
        items = value.is_a?(Array) ? value : [value]
        items.each { |item| collect_md_model(item, klass, seen, out) }
      end
      out
    end
  end

  describe 'cross-format' do
    let(:latex_source) do
      "\\begin{document}\nSee \\cite[p.~3]{a,b}.\n\\end{document}\n"
    end

    it 'keeps a LaTeX citation a citation in AsciiDoc and Markdown' do
      adoc = Ceradoc.convert(latex_source, from: :latex, to: :asciidoc)
      md = Ceradoc.convert(latex_source, from: :latex, to: :markdown)

      expect(adoc).to include('cite:[a,b,locator=p.~3]')
      expect(adoc).not_to include('<<a,b>>')
      expect(md).to include('cite:[a,b,locator=p.~3]')
      expect(md).not_to include('[a,b](#a,b)')
    end

    it 'carries every citation field between AsciiDoc and Markdown' do
      core = Ceradoc.parse(adoc_source, format: :asciidoc)
      md = Ceradoc.serialize(core, to: :markdown)
      md_core = Ceradoc.parse(md, format: :markdown)

      citations = deep_find_all(md_core, Ceradoc::CoreModel::CitationElement)
      expect(citations.length).to eq(1)
      expect_citation(citations.first)
      expect(Ceradoc.serialize(md_core, to: :asciidoc))
        .to include('cite:[a,b,locator=p.~3,prefix=see,suffix=and the corrigendum]')
    end
  end
end
