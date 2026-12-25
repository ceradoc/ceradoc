# frozen_string_literal: true

require 'spec_helper'

# A literal `|` inside a table cell is the cell delimiter when the table is
# read again, so AsciiDoc writes it escaped (`\|`). The parser consumes the
# escape — CoreModel stores the semantic text — so every serializer has to
# restore it. The round-trip corpus caught this on docs/_references/
# feature-matrix.adoc, whose "Variable delimiters" cell mentions `|===`.
RSpec.describe 'table cell delimiter escaping' do
  let(:source) do
    <<~'ADOC'
      [cols="1,1"]
      |===
      |a `x\|y` b |c
      |===
    ADOC
  end
  let(:core) { Ceradoc.parse(source, format: :asciidoc) }

  def first_table(document)
    Array(document.children).find { |child| child.is_a?(Ceradoc::CoreModel::Table) }
  end

  it 'restores the escaped delimiter in CoreModel serialization' do
    output = Ceradoc.serialize(core, to: :asciidoc)

    expect(output).to include('`x\|y`')
  end

  it 'reads the serialized cell back as the same two cells' do
    reparsed = Ceradoc.parse(Ceradoc.serialize(core, to: :asciidoc), format: :asciidoc)
    cells = first_table(reparsed).rows.first.cells

    expect(cells.size).to eq(2)
    expect(cells.first.content).to eq('a x|y b')
    expect(cells.last.content).to eq('c')
  end

  it 'keeps the serialized table a fixed point' do
    output = Ceradoc.serialize(core, to: :asciidoc)

    expect(Ceradoc.serialize(Ceradoc.parse(output, format: :asciidoc), to: :asciidoc)).to eq(output)
  end

  it 'restores the escaped delimiter on the direct asciidoc conversion lane' do
    output = Ceradoc.convert(source, from: :asciidoc, to: :asciidoc)

    expect(output).to include('`x\|y`')
  end

  it 'restores the escaped delimiter in the format-model serializer' do
    output = Ceradoc::AsciiDoc.parse(source).to_adoc

    expect(output).to include('`x\|y`')
  end

  it 'does not mutate the serialized tree' do
    before = core.to_json

    Ceradoc.serialize(core, to: :asciidoc)

    expect(core.to_json).to eq(before)
  end

  it 'returns the same object when the tree has no table cell text' do
    document = Ceradoc::CoreModel::DocumentElement.new(
      children: [Ceradoc::CoreModel::ParagraphBlock.new(content: 'no table')]
    )

    expect(Ceradoc::AsciiDoc::Transform::TableCellEscaping.apply(document)).to equal(document)
  end
end
