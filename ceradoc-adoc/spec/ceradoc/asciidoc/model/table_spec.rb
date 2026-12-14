# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::AsciiDoc::Model::Table do
  describe '#initialize' do
    it 'creates table with id' do
      table = described_class.new(id: 'my-table')

      expect(table.id).to eq('my-table')
    end

    it 'creates table with title' do
      table = described_class.new(title: 'My Table')

      expect(table.title).to eq('My Table')
    end

    it 'creates table with rows' do
      cell = Ceradoc::AsciiDoc::Model::TableCell.new(content: [])
      row = Ceradoc::AsciiDoc::Model::TableRow.new(columns: [cell])
      table = described_class.new(rows: [row])

      expect(table.rows).to eq([row])
    end
  end
end

RSpec.describe Ceradoc::AsciiDoc::Model::TableRow do
  describe '#initialize' do
    it 'creates row with columns' do
      cell = Ceradoc::AsciiDoc::Model::TableCell.new(content: [])
      row = described_class.new(columns: [cell])

      expect(row.columns).to eq([cell])
    end
  end
end

RSpec.describe Ceradoc::AsciiDoc::Model::TableCell do
  describe '#initialize' do
    it 'creates cell with content' do
      text = Ceradoc::AsciiDoc::Model::TextElement.new(content: 'Cell content')
      cell = described_class.new(content: [text])

      expect(cell.content).to eq([text])
    end

    it 'creates cell with alignattr' do
      cell = described_class.new(content: [], alignattr: '>')

      expect(cell.alignattr).to eq('>')
    end

    it 'creates cell with colrowattr' do
      cell = described_class.new(content: [], colrowattr: '2.1')

      expect(cell.colrowattr).to eq('2.1')
    end

    it 'creates cell with style' do
      cell = described_class.new(content: [], style: 'a')

      expect(cell.style).to eq('a')
    end
  end

  describe '#asciidoc?' do
    it "returns true when style includes 'a'" do
      cell = described_class.new(content: [], style: 'a')

      expect(cell.asciidoc?).to be true
    end

    it "returns false when style does not include 'a'" do
      cell = described_class.new(content: [], style: 'h')

      expect(cell.asciidoc?).to be false
    end
  end
end

# A table crossing the CoreModel hub keeps its grid geometry: the
# FromCoreModel transformer carries colspan/rowspan/header onto the
# AsciiDoc model, and the cell serializer terminates a span spec with
# the + AsciiDoc requires ("2+h|", ".2+|").
RSpec.describe 'table spans through the hub' do
  def core_table
    Ceradoc::CoreModel::Table.new(
      rows: [
        Ceradoc::CoreModel::TableRow.new(
          cells: [
            Ceradoc::CoreModel::TableCell.new(content: 'Head', colspan: 2,
                                              rowspan: 2, header: true),
            Ceradoc::CoreModel::TableCell.new(content: 'Top', header: true)
          ],
          header: true
        ),
        Ceradoc::CoreModel::TableRow.new(
          cells: [Ceradoc::CoreModel::TableCell.new(content: 'Body')]
        )
      ]
    )
  end

  it 'carries colspan, rowspan and the header flag onto the model' do
    table = Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(core_table)

    expect(table.rows[0].columns[0].colspan).to eq(2)
    expect(table.rows[0].columns[0].rowspan).to eq(2)
    expect(table.rows[0].columns[0].style).to eq('h')
    expect(table.rows[0].header).to be true
  end

  it 'serializes a span spec with its + terminator' do
    table = Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(core_table)
    adoc = Ceradoc::AsciiDoc::Serializer::ElementRegistry.lookup(table.class)
    text = adoc.new.to_adoc(table)

    expect(text).to include('2.2+h|')
  end
end
