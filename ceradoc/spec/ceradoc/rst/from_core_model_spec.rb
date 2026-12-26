# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Rst::Transform::FromCoreModel do
  subject(:model) { described_class.transform(core) }

  def deep_find(node, klass, seen = {}.compare_by_identity)
    return nil unless node.is_a?(Ceradoc::Rst::Model::Base)
    return nil if seen[node]

    seen[node] = true
    return node if node.is_a?(klass)

    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      Array(value.is_a?(Array) ? value : [value]).each do |item|
        found = deep_find(item, klass, seen)
        return found if found
      end
    end
    nil
  end

  context 'with a CoreModel document built in Ruby' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        title: 'Doc',
        attributes: Ceradoc::CoreModel::Metadata.new(
          entries: [Ceradoc::CoreModel::MetadataEntry.new(key: 'Author', value: 'Alice')]
        ),
        children: [
          Ceradoc::CoreModel::SectionElement.new(
            level: 2, title: 'One',
            children: [
              Ceradoc::CoreModel::ParagraphBlock.new(
                content: 'Hi',
                children: [
                  Ceradoc::CoreModel::TextContent.new(text: 'Hi '),
                  Ceradoc::CoreModel::BoldElement.new(content: 'there'),
                  Ceradoc::CoreModel::LinkElement.new(target: 'https://example.com', content: 'link')
                ]
              ),
              Ceradoc::CoreModel::ListBlock.new(
                marker_type: 'ordered',
                items: [Ceradoc::CoreModel::ListItem.new(marker: '1.', content: 'first')]
              ),
              Ceradoc::CoreModel::QuoteBlock.new(
                content: 'quoted',
                children: [Ceradoc::CoreModel::ParagraphBlock.new(content: 'quoted')]
              ),
              Ceradoc::CoreModel::SourceBlock.new(content: 'puts 1', language: 'ruby')
            ]
          )
        ]
      )
    end

    it 'produces the typed RST document with the title and docinfo fields' do
      expect(model).to be_a(Ceradoc::Rst::Model::Document)
      expect(model.title).to be_a(Ceradoc::Rst::Model::Title)
      expect(model.title.text).to eq('Doc')
      expect(model.blocks.first).to be_a(Ceradoc::Rst::Model::FieldList)
      expect(model.blocks.first.fields.first.name).to eq('Author')
    end

    it 'rebuilds the section with the adornment of its level' do
      section = model.blocks.grep(Ceradoc::Rst::Model::Section).first
      expect(section.level).to eq(2)
      expect(section.adornment).to eq('~')
    end

    it 'rebuilds typed inline markup' do
      paragraph = deep_find(model, Ceradoc::Rst::Model::Paragraph)
      classes = paragraph.children.map(&:class)
      expect(classes).to include(Ceradoc::Rst::Model::Text)
      expect(classes).to include(Ceradoc::Rst::Model::Strong)
      expect(classes).to include(Ceradoc::Rst::Model::Reference)
      link = paragraph.children.find { |c| c.is_a?(Ceradoc::Rst::Model::Reference) }
      expect(link.target).to eq('https://example.com')
    end

    it 'rebuilds an ordered list as an EnumeratedList' do
      list = deep_find(model, Ceradoc::Rst::Model::EnumeratedList)
      expect(list.enumerator).to eq('1.')
      expect(list.items.first.text).to eq('first')
    end

    it 'falls back to a block quote content when it has no typed children' do
      quote = deep_find(model, Ceradoc::Rst::Model::BlockQuote)
      expect(quote.blocks.first).to be_a(Ceradoc::Rst::Model::Paragraph)
    end

    it 'maps a SourceBlock with a language onto a code directive literal block' do
      literal = deep_find(model, Ceradoc::Rst::Model::LiteralBlock)
      expect(literal.directive).to eq('code')
      expect(literal.language).to eq('ruby')
    end
  end

  context 'with a SourceBlock in the doctest language' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        children: [Ceradoc::CoreModel::SourceBlock.new(content: ">>> 1\n1", language: 'pycon')]
      )
    end

    it 'rebuilds a doctest block' do
      expect(model.blocks.first).to be_a(Ceradoc::Rst::Model::DoctestBlock)
    end
  end

  context 'with a CoreModel table' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        children: [
          Ceradoc::CoreModel::Table.new(
            rows: [
              Ceradoc::CoreModel::TableRow.new(
                header: true,
                cells: [Ceradoc::CoreModel::TableCell.new(content: 'h1', header: true),
                        Ceradoc::CoreModel::TableCell.new(content: 'h2', header: true)]
              ),
              Ceradoc::CoreModel::TableRow.new(
                cells: [Ceradoc::CoreModel::TableCell.new(content: 'a'),
                        Ceradoc::CoreModel::TableCell.new(content: 'b')]
              )
            ]
          )
        ]
      )
    end

    it 'rebuilds a grid table with its header count' do
      table = model.blocks.first
      expect(table).to be_a(Ceradoc::Rst::Model::GridTable)
      expect(table.header_rows).to eq(1)
      expect(table.rows.last.cells.map(&:text)).to eq(%w[a b])
    end
  end

  context 'with an anchored CoreModel block' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        children: [
          Ceradoc::CoreModel::ParagraphBlock.new(
            id: 'anchor', content: 'Text.',
            children: [Ceradoc::CoreModel::TextContent.new(text: 'Text.')]
          )
        ]
      )
    end

    it 'writes the internal target before the anchored block' do
      expect(model.blocks.map(&:class))
        .to eq([Ceradoc::Rst::Model::Target, Ceradoc::Rst::Model::Paragraph])
      expect(model.blocks.first.name).to eq('anchor')
    end
  end

  context 'with a CoreModel definition list carrying inline children' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        children: [
          Ceradoc::CoreModel::DefinitionList.new(
            items: [
              Ceradoc::CoreModel::DefinitionItem.new(
                term: 'term', terms: ['term'],
                term_children: [Ceradoc::CoreModel::TextContent.new(text: 'term')],
                definitions: ['with *inline* markup'],
                definition_children: [
                  Ceradoc::CoreModel::ParagraphBlock.new(
                    content: 'with *inline* markup',
                    children: [Ceradoc::CoreModel::TextContent.new(text: 'with '),
                               Ceradoc::CoreModel::ItalicElement.new(content: 'inline'),
                               Ceradoc::CoreModel::TextContent.new(text: ' markup')]
                  )
                ]
              )
            ]
          )
        ]
      )
    end

    it 'rebuilds the definition body from its typed children' do
      list = model.blocks.first
      expect(list).to be_a(Ceradoc::Rst::Model::DefinitionList)
      paragraph = list.items.first.definitions.first.blocks.first
      expect(paragraph.children.map(&:class)).to include(Ceradoc::Rst::Model::Emphasis)
    end
  end

  context 'with an inline element at block position' do
    # The correspondence table's per-class inline hooks describe the INLINE
    # position only. A CoreModel inline carrier that reaches block position is
    # a paragraph of its own whatever its specific class, so block dispatch
    # resolves it to the generic entry rather than to its inline hook.
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        title: 'Doc',
        children: [
          Ceradoc::CoreModel::BoldElement.new(
            content: 'bold', children: [Ceradoc::CoreModel::TextContent.new(text: 'bold')]
          ),
          Ceradoc::CoreModel::LinkElement.new(target: 'https://example.com', content: 'link'),
          Ceradoc::CoreModel::FootnoteElement.new(id: '1', target: '1', content: '1')
        ]
      )
    end

    it 'emits a paragraph for each, not the inline construct' do
      # The FootnoteElement carries an id, so an anchor Target is written
      # before its block as usual; it is not a conversion of the node.
      converted = model.blocks.reject { |block| block.is_a?(Ceradoc::Rst::Model::Target) }
      expect(converted).not_to be_empty
      expect(converted.map(&:class)).to all(eq(Ceradoc::Rst::Model::Paragraph))
    end

    it 'still emits the inline construct in inline position' do
      inline = Ceradoc::CoreModel::ParagraphBlock.new(
        content: 'bold',
        children: [
          Ceradoc::CoreModel::BoldElement.new(
            content: 'bold', children: [Ceradoc::CoreModel::TextContent.new(text: 'bold')]
          )
        ]
      )
      paragraph = described_class.transform(
        Ceradoc::CoreModel::DocumentElement.new(children: [inline])
      ).blocks.first
      expect(paragraph.children.first).to be_a(Ceradoc::Rst::Model::Strong)
    end
  end

  context 'with a node RST cannot represent' do
    let(:core) do
      Ceradoc::CoreModel::DocumentElement.new(
        children: [Ceradoc::CoreModel::Abbreviation.new(term: 'API', definition: 'Application')]
      )
    end

    it 'raises instead of silently dropping the node' do
      expect { model }.to raise_error(ArgumentError, /no RST mapping for/)
    end
  end
end
