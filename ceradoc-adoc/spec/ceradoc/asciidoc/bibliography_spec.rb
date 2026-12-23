# frozen_string_literal: true

require 'spec_helper'

# #585: a [bibliography] section parses into a typed CoreModel::Bibliography
# with one BibliographyEntry per `* [[[anchor,docid]]], ref text` item, so
# citations can join entries through the model instead of over text.
RSpec.describe 'AsciiDoc bibliography entries' do
  def bibliographies(node)
    found = []
    found << node if node.is_a?(Ceradoc::CoreModel::Bibliography)
    Array(node.respond_to?(:children) ? node.children : []).each do |child|
      found.concat(bibliographies(child)) if child.is_a?(Ceradoc::CoreModel::Base)
    end
    found
  end

  let(:adoc) do
    <<~ADOC
      [bibliography]
      == Bibliography

      * [[[bib1,ISO 32000-2]]], _Document management — Portable document format_
      * [[[bib2,ISO 16684-1]]], _Graphic technology — Extensible metadata platform_
    ADOC
  end

  let(:doc) { Ceradoc.parse(adoc, format: :asciidoc) }

  it 'lifts the section into a CoreModel::Bibliography with typed entries' do
    bib = bibliographies(doc).first

    expect(bib).not_to be_nil
    expect(bib.title).to eq('Bibliography')
    expect(bib.entries.map(&:anchor_name)).to eq(%w[bib1 bib2])
    expect(bib.entries.map(&:document_id)).to eq(['ISO 32000-2', 'ISO 16684-1'])
  end

  it 'flattens the inline ref text to the rendered text' do
    expect(bibliographies(doc).first.entries.first.ref_text)
      .to eq('Document management — Portable document format')
  end

  it 'accepts an entry without a document_id' do
    nested = "= Doc\n\n== Normative references\n\n[bibliography]\n== Bibliography\n\n* [[[bib3]]], Title\n"
    entry = bibliographies(Ceradoc.parse(nested, format: :asciidoc)).first.entries.first

    expect([entry.anchor_name, entry.document_id, entry.ref_text]).to eq(['bib3', nil, 'Title'])
  end

  it 'serializes back to the canonical AsciiDoc form' do
    canonical = <<~ADOC
      [bibliography]
      == Bibliography

      * [[[bib1,ISO 32000-2]]], Document management — Portable document format
      * [[[bib2,ISO 16684-1]]], Graphic technology — Extensible metadata platform
    ADOC

    expect(Ceradoc.serialize(doc, to: :asciidoc)).to eq(canonical)
  end
end
