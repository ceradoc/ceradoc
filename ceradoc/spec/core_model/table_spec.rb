# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::CoreModel::Table do
  describe '.new' do
    let(:header_cell) { Ceradoc::CoreModel::TableCell.new(content: 'Name', header: true) }
    let(:data_cell) { Ceradoc::CoreModel::TableCell.new(content: 'Value') }
    let(:header_row) { Ceradoc::CoreModel::TableRow.new(cells: [header_cell, header_cell], header: true) }
    let(:data_row) { Ceradoc::CoreModel::TableRow.new(cells: [data_cell, data_cell]) }

    it 'creates a table with rows' do
      table = described_class.new(
        title: 'Data Table',
        rows: [header_row, data_row]
      )

      expect(table.title).to eq('Data Table')
      expect(table.rows).to be_an(Array)
      expect(table.rows.count).to eq(2)
    end

    it 'creates a table with formatting options' do
      table = described_class.new(
        grid: 'all',
        width: '100%'
      )

      expect(table.grid).to eq('all')
      expect(table.width).to eq('100%')
    end
  end

  describe '#semantically_equivalent?' do
    let(:cell_a) { Ceradoc::CoreModel::TableCell.new(content: 'A') }
    let(:cell_b) { Ceradoc::CoreModel::TableCell.new(content: 'B') }
    let(:row_a) { Ceradoc::CoreModel::TableRow.new(cells: [cell_a]) }
    let(:row_b) { Ceradoc::CoreModel::TableRow.new(cells: [cell_b]) }

    let(:table) { described_class.new(rows: [row_a]) }
    let(:duplicate) { described_class.new(rows: [row_a]) }
    let(:table_with_other_row) { described_class.new(rows: [row_b]) }

    it 'returns true for identical tables' do
      expect(table.semantically_equivalent?(duplicate)).to be true
    end

    it 'returns false for tables with different rows' do
      expect(table.semantically_equivalent?(table_with_other_row)).to be false
    end
  end

  describe 'inheritance' do
    it 'inherits from CoreModel::Base' do
      expect(described_class.superclass).to eq(Ceradoc::CoreModel::Base)
    end
  end
end

RSpec.describe Ceradoc::CoreModel::TableRow do
  describe '.new' do
    it 'creates a row with cells' do
      cell1 = Ceradoc::CoreModel::TableCell.new(content: 'Cell 1')
      cell2 = Ceradoc::CoreModel::TableCell.new(content: 'Cell 2')
      row = described_class.new(cells: [cell1, cell2])

      expect(row.cells).to be_an(Array)
      expect(row.cells.count).to eq(2)
    end

    it 'creates a header row' do
      row = described_class.new(cells: [], header: true)

      expect(row.header).to be true
    end
  end
end

RSpec.describe Ceradoc::CoreModel::TableCell do
  describe '.new' do
    it 'creates a cell with content' do
      cell = described_class.new(content: 'Cell content')

      expect(cell.content).to eq('Cell content')
    end

    it 'creates a cell with formatting options' do
      cell = described_class.new(
        content: 'Spanning cell',
        alignment: 'center',
        colspan: 2,
        rowspan: 1,
        header: true
      )

      expect(cell.alignment).to eq('center')
      expect(cell.colspan).to eq(2)
      expect(cell.rowspan).to eq(1)
      expect(cell.header).to be true
    end
  end
end
