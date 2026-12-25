# frozen_string_literal: true

require 'spec_helper'

# The ceradoc-rs revision this gem pins does not know
# CoreModel::CitationElement yet (#615). The AsciiDoc and Markdown lanes
# cross that engine, so both degrade a citation to the cross-reference the
# engine can express, instead of raising (Markdown) or flattening it to bare
# text (AsciiDoc).
#
# This suite pins the degraded output, so removing the degradation without the
# engine learning the node fails here rather than in a user's conversion. When
# the pin is bumped past a revision that maps CitationElement, delete the two
# Transform::EngineDegradation modules, their four call sites, and this file
# together — the correct output becomes a real citation, not a hyperlink.
RSpec.describe 'pinned-engine citation degradation' do
  let(:latex_source) do
    "\\begin{document}\nSee \\cite{key} and \\cite[p.~3]{a,b} plus \\ref{sec:x}.\n\\end{document}\n"
  end
  let(:latex_cite) { 'See \cite{key} and \cite[p.~3]{a,b} plus \ref{sec:x}.' }

  def citation_document(*inlines)
    Ceradoc::CoreModel::DocumentElement.new(
      children: [
        Ceradoc::CoreModel::ParagraphBlock.new(
          content: 'Cite key.',
          children: inlines
        )
      ]
    )
  end

  def citation(keys: ['key'], locator: nil)
    Ceradoc::CoreModel::CitationElement.new(
      keys: keys,
      locator: locator,
      content: Array(keys).join(',')
    )
  end

  shared_examples 'a lane that degrades a citation' do
    it 'serializes the citation as a hyperlink rather than raising' do
      document = citation_document(Ceradoc::CoreModel::TextContent.new(text: 'Cite '),
                                   citation,
                                   Ceradoc::CoreModel::TextContent.new(text: '.'))

      expect { serialize.call(document) }.not_to raise_error
      expect(serialize.call(document)).to include(hyperlink)
    end

    it 'carries every cited key into the degraded target' do
      output = serialize.call(citation_document(citation(keys: %w[a b])))

      expect(output).to include('a,b')
    end

    it 'does not mutate the caller tree' do
      document = citation_document(citation)
      before = document.to_json

      serialize.call(document)

      expect(document.to_json).to eq(before)
      expect(document.children.first.children).to include(an_instance_of(Ceradoc::CoreModel::CitationElement))
    end

    it 'returns the very same object when the tree carries no citation' do
      plain = citation_document(Ceradoc::CoreModel::TextContent.new(text: 'no citation here'))

      expect(degradation.apply(plain)).to equal(plain)
    end

    it 'leaves a cross-reference alone' do
      document = citation_document(
        Ceradoc::CoreModel::CrossReferenceElement.new(target: 'sec:x', content: 'sec:x')
      )

      expect(degradation.apply(document)).to equal(document)
    end
  end

  describe 'AsciiDoc lane' do
    let(:hyperlink) { '<<key>>' }
    let(:serialize) { ->(doc) { Ceradoc::AsciiDoc.serialize(doc) } }
    let(:degradation) { Ceradoc::AsciiDoc::Transform::EngineDegradation }

    it_behaves_like 'a lane that degrades a citation'

    it 'reaches the format model as a cross-reference, not a citation' do
      model = Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(citation_document(citation))

      expect(model.to_json).not_to include('CitationElement')
      expect(model.to_json).to include('CrossReference')
    end

    it 'degrades a citation nested in a table cell' do
      table = Ceradoc::CoreModel::Table.new(
        rows: [
          Ceradoc::CoreModel::TableRow.new(
            cells: [Ceradoc::CoreModel::TableCell.new(children: [citation])]
          )
        ]
      )
      document = Ceradoc::CoreModel::DocumentElement.new(children: [table])

      expect(Ceradoc::AsciiDoc.serialize(document)).to include('<<key>>')
    end
  end

  describe 'Markdown lane' do
    let(:hyperlink) { '[key](#key)' }
    let(:serialize) { ->(doc) { Ceradoc::Markdown.serialize(doc) } }
    let(:degradation) { Ceradoc::Markdown::Transform::EngineDegradation }

    it_behaves_like 'a lane that degrades a citation'

    it 'reaches the format model as a cross-reference, not a citation' do
      model = Ceradoc::Markdown::Transform::FromCoreModel.transform(citation_document(citation))

      expect(model.to_json).not_to include('CitationElement')
      expect(model.to_json).to include('CrossReference')
    end
  end

  describe 'end to end' do
    it 'keeps \cite through LaTeX and hyperlinks it everywhere else' do
      expect(Ceradoc.convert(latex_source, from: :latex, to: :latex)).to include(latex_cite)
      expect(Ceradoc.convert(latex_source, from: :latex, to: :asciidoc)).to include('<<key>>')
      expect(Ceradoc.convert(latex_source, from: :latex, to: :markdown)).to include('[key](#key)')
    end

    it 'still answers \\ref with a cross-reference' do
      expect(Ceradoc.convert(latex_source, from: :latex, to: :asciidoc)).to include('<<sec:x>>')
    end

    it 'keeps the typed citation in CoreModel — the degradation is per lane' do
      core = Ceradoc.parse(latex_source, format: :latex)

      Ceradoc::AsciiDoc.serialize(core)

      expect(Ceradoc.serialize(core, to: :latex)).to include(latex_cite)
    end
  end
end
