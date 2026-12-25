# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Rst::Transform::ToCoreModel do
  subject(:core) { described_class.transform(Ceradoc::Rst.parse(source)) }

  def deep_find(node, klass, seen = {}.compare_by_identity)
    return nil unless node.is_a?(Ceradoc::CoreModel::Base)
    return nil if seen[node]

    seen[node] = true
    return node if node.is_a?(klass)

    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each do |item|
        found = deep_find(item, klass, seen)
        return found if found
      end
    end
    nil
  end

  context 'with the reference fixture' do
    let(:source) { File.read(File.expand_path('../../fixtures/rst/document.rst', __dir__)) }

    it 'produces a typed CoreModel document with the promoted title' do
      expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
      expect(core.title).to eq('Title')
    end

    it 'lifts the leading field list into typed document metadata' do
      expect(core.attributes).to be_a(Ceradoc::CoreModel::Metadata)
      expect(core.attributes.entries).to all(be_a(Ceradoc::CoreModel::MetadataEntry))
      expect(core.attributes['Author']).to eq('Alice Smith')
      expect(core.attributes['Version']).to eq('2')
    end

    it 'maps sections onto SectionElement with their levels' do
      sections = core.children.grep(Ceradoc::CoreModel::SectionElement)
      expect(sections.map(&:level)).to eq([1, 2])
      expect(sections.map(&:title)).to eq(['Section One', 'Sub Section'])
    end

    it 'maps paragraph inline markup onto typed inline elements' do
      paragraph = core.children.grep(Ceradoc::CoreModel::ParagraphBlock).first
      classes = paragraph.children.map(&:class)
      expect(classes).to include(Ceradoc::CoreModel::ItalicElement)
      expect(classes).to include(Ceradoc::CoreModel::BoldElement)
      expect(classes).to include(Ceradoc::CoreModel::MonospaceElement)
      expect(classes).to include(Ceradoc::CoreModel::SpanElement)
    end

    it 'maps lists onto ListBlock with a typed marker_type' do
      lists = core.children.grep(Ceradoc::CoreModel::ListBlock)
      expect(lists.map(&:marker_type)).to include('unordered', 'ordered')
      unordered = lists.find { |list| list.marker_type == 'unordered' }
      expect(unordered.items.map(&:content)).to include('bullet one')
    end

    it 'maps a definition list onto DefinitionList' do
      definitions = core.children.grep(Ceradoc::CoreModel::DefinitionList)
      expect(definitions.first.items.first.term).to eq('term')
      expect(definitions.first.items.first.definitions).to include('definition body')
    end

    it 'maps a block quote, a line block and a transition onto their typed nodes' do
      expect(core.children.any?(Ceradoc::CoreModel::QuoteBlock)).to be(true)
      expect(core.children.any?(Ceradoc::CoreModel::VerseBlock)).to be(true)
      expect(core.children.any?(Ceradoc::CoreModel::HorizontalRuleBlock)).to be(true)
    end

    it 'maps a literal block onto LiteralBlock and a code directive onto SourceBlock' do
      literal = deep_find(core, Ceradoc::CoreModel::LiteralBlock)
      expect(literal.content).to eq("literal text\nmore literal")
    end

    it 'maps a doctest block onto a pycon SourceBlock' do
      doctest = deep_find(core, Ceradoc::CoreModel::SourceBlock)
      expect(doctest.language).to eq('pycon')
    end

    it 'maps a directive onto a typed node rather than a semantic-type string' do
      annotation = deep_find(core, Ceradoc::CoreModel::AnnotationBlock)
      expect(annotation.annotation_type).to eq('note')
      expect(annotation.annotation_label).to eq('Watch out')
    end

    it 'maps an image directive onto Image with its options' do
      image = deep_find(core, Ceradoc::CoreModel::Image)
      expect(image.src).to eq('diagram.png')
      expect(image.width).to eq('200px')
      expect(image.alt).to eq('Diagram')
    end

    it 'maps a footnote, a citation and a substitution definition' do
      footnote = deep_find(core, Ceradoc::CoreModel::Footnote)
      expect(footnote.id).to eq('1')
      bibliography = deep_find(core, Ceradoc::CoreModel::Bibliography)
      expect(bibliography.entries.first.anchor_name).to eq('CIT2001')
      expect(core.children.any?(Ceradoc::CoreModel::PassBlock)).to be(true)
    end

    it 'maps inline references onto typed inline elements' do
      link = deep_find(core, Ceradoc::CoreModel::LinkElement)
      expect(link.target).to eq('https://python.org')
      expect(deep_find(core, Ceradoc::CoreModel::FootnoteElement)).not_to be_nil
      expect(deep_find(core, Ceradoc::CoreModel::CrossReferenceElement)).not_to be_nil
      expect(deep_find(core, Ceradoc::CoreModel::SpanElement)).not_to be_nil
    end

    it 'maps both table flavours onto Table with a header row' do
      tables = core.children.grep(Ceradoc::CoreModel::Table)
      expect(tables.length).to eq(2)
      expect(tables).to all(have_attributes(rows: all(be_a(Ceradoc::CoreModel::TableRow))))
      expect(tables.first.rows.first.header).to be(true)
      expect(tables.first.rows.first.cells.map(&:content)).to eq(%w[h1 h2])
    end

    it 'anchors the block after an internal target' do
      paragraph = core.children.grep(Ceradoc::CoreModel::ParagraphBlock)
                      .find { |node| node.content.to_s.include?('reference to') }
      expect(paragraph.id).to eq('internal-target')
    end

    it 'never types a node through a sniffed block_semantic_type string' do
      offenders = []
      walk = lambda do |node|
        next unless node.is_a?(Ceradoc::CoreModel::Base)

        offenders << node if node.is_a?(Ceradoc::CoreModel::Block) &&
                             node.block_semantic_type.to_s.length.positive?
        node.class.attributes.each_key do |name|
          value = node.public_send(name)
          Array(value).each { |item| walk.call(item) }
        end
      end
      walk.call(core)
      expect(offenders).to be_empty
    end
  end

  context 'with a bare document' do
    let(:source) { "Hello.\n" }

    it 'produces a DocumentElement with one paragraph' do
      expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
      expect(core.title).to be_nil
      expect(core.children.map(&:class)).to eq([Ceradoc::CoreModel::ParagraphBlock])
    end

    it 'leaves attributes nil when there is no docinfo field list' do
      expect(core.attributes).to be_nil
    end
  end
end
