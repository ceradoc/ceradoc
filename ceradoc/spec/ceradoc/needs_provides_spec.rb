# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'CoreModel needs/provides interface (#590)' do
  let(:source) do
    "== title\n\nusing an anchor like <<external-anchor>>, external <<bib,clause=123>>\n"
  end
  let(:core) { Ceradoc.parse(source, format: :asciidoc) }
  let(:section) { core.children.first }

  it 'gives a node its aggregated needs and provides' do
    expect(section).to be_a(Ceradoc::CoreModel::SectionElement)
    expect(section.id).to eq('_title')

    expect(section.needs).to be_a(Ceradoc::Reference::Needs)
    expect(section.needs.to_hash).to eq(
      'anchors' => ['external-anchor'],
      'bib' => [{ 'id' => 'bib', 'clause' => '123' }]
    )
    expect(section.provides).to be_a(Ceradoc::Reference::Provides)
    expect(section.provides.to_hash).to eq(
      'clause' => [{ 'id' => 'title', 'clause' => '_title' }]
    )
  end

  it 'builds a document-level view keyed by node id' do
    view = Ceradoc::Reference::NeedsProvides.from_document(core)

    expect(view).to be_a(Ceradoc::Reference::NeedsProvides)
    entry = view['_title']
    expect(entry).not_to be_nil
    expect(entry.needs.to_hash).to eq(section.needs.to_hash)
    expect(entry.provides.to_hash).to eq(section.provides.to_hash)
  end

  it 'preserves xref reference args structurally and classifies citations' do
    xrefs = section.children.first.children
                   .grep(Ceradoc::CoreModel::CrossReferenceElement)

    plain, bib = xrefs
    expect(plain.target).to eq('external-anchor')
    expect(plain.content).to eq('external-anchor')
    expect(plain.reference_args).to be_empty
    expect(plain.edge.kind).to eq('navigation')
    expect(plain.edge.address.target).to eq('external-anchor')
    expect(plain.edge.address.fragment).to be_nil

    expect(bib.target).to eq('bib')
    expect(bib.content).to be_nil
    expect(bib.reference_args.map { |arg| [arg.name, arg.value] }).to eq([%w[clause 123]])
    expect(bib.edge.kind).to eq('citation')
    expect(bib.edge.address.scheme).to eq('anchor')
    expect(bib.edge.address.target).to eq('bib')
    expect(bib.edge.address.fragment).to eq('123')
    expect(bib.edge.options).to be_a(Ceradoc::Reference::Edge::CitationOptions)
  end

  it 'round-trips xref args through AsciiDoc' do
    text = Ceradoc.serialize(core, to: :asciidoc)

    expect(text).to include('<<external-anchor>>')
    expect(text).to include('<<bib,clause=123>>')
  end

  it 'keeps structured args through the AsciiDoc semantic adapter' do
    doc = Ceradoc::AsciiDoc.parse(source)
    core = Ceradoc::AsciiDoc::MetanormaInput.transform(doc)
    bib = core.children.first.children.first.children
                .grep(Ceradoc::CoreModel::CrossReferenceElement).last

    expect(bib.content).to be_nil
    expect(bib.reference_args.map { |arg| [arg.name, arg.value] }).to eq([%w[clause 123]])
    expect(bib.edge.kind).to eq('citation')
    expect(bib.edge.address.fragment).to eq('123')
  end

  it 'derives edges and needs for Markdown internal xrefs' do
    model = Ceradoc::Markdown.parse("[see anchor](#anchor)\n")
    core = Ceradoc::Markdown::MetanormaInput.transform(model)
    xref = core.children.first.children
               .grep(Ceradoc::CoreModel::CrossReferenceElement).first

    expect(xref.edges.map(&:kind)).to eq(['navigation'])
    expect(xref.edge.address.scheme).to eq('anchor')
    expect(xref.edge.address.target).to eq('anchor')
    expect(xref.needs.to_hash).to eq('anchors' => ['anchor'])
  end

  it 'resolves needs through the existing Catalog and Resolver' do
    doc = Ceradoc.parse("[[title]]\n== title\n\nSee <<title>>.\n", format: :asciidoc)
    view = Ceradoc::Reference::NeedsProvides.from_document(doc)

    results = view.resolve('title')
    expect(results.map(&:class)).to eq([Ceradoc::Reference::Result::Resolved])
    expect(results.first.target.id).to eq('title')
  end
end
