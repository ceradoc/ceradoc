# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'RST round-trip through CoreModel' do
  def roundtrip(text)
    Ceradoc.serialize(Ceradoc.parse(text, format: :rst), to: :rst)
  end

  def reparse(text)
    Ceradoc::Rst.parse(roundtrip(text))
  end

  it 'is byte-identical for a canonical document' do
    source = <<~RST
      Title
      =====

      Body paragraph.

      Section
      -------

      * one
      * two
    RST
    expect(roundtrip(source)).to eq(source)
  end

  it 'preserves section titles and levels' do
    document = reparse("A\n=\n\nB\n-\n\nC\n~\n")
    levels = document.blocks.map(&:level)
    titles = document.blocks.map(&:title)
    expect(levels).to eq([1, 2])
    expect(titles).to eq(%w[B C])
    expect(document.title.text).to eq('A')
  end

  it 'preserves field-list metadata' do
    document = reparse("T\n=\n\n:Author: Alice\n:Version: 2\n")
    fields = document.blocks.grep(Ceradoc::Rst::Model::FieldList).first
    expect(fields.fields.map(&:name)).to eq(%w[Author Version])
    expect(fields.fields.map(&:value)).to eq(%w[Alice 2])
  end

  it 'preserves directive name, argument, options and content' do
    document = reparse(".. note:: Careful\n   :class: warn\n\n   Body.\n")
    directive = document.blocks.grep(Ceradoc::Rst::Model::Directive).first
    expect(directive.name).to eq('note')
    expect(directive.argument).to eq('Careful')
    expect(directive.options.map(&:name)).to eq(['class'])
    expect(directive.blocks.first.text).to eq('Body.')
  end

  it 'preserves interpreted-text roles' do
    document = reparse("T\n=\n\nSee :ref:`label` here.\n")
    paragraph = document.blocks.grep(Ceradoc::Rst::Model::Paragraph).first
    role = paragraph.children.find { |c| c.is_a?(Ceradoc::Rst::Model::InterpretedText) }
    expect(role.role).to eq('ref')
    expect(role.text).to eq('label')
  end

  it 'preserves lists' do
    document = reparse("T\n=\n\n* a\n* b\n\n1. c\n2. d\n")
    bullet = document.blocks.grep(Ceradoc::Rst::Model::BulletList).first
    enumerated = document.blocks.grep(Ceradoc::Rst::Model::EnumeratedList).first
    expect(bullet.items.map(&:text)).to eq(%w[a b])
    expect(enumerated.items.map(&:text)).to eq(%w[c d])
  end

  it 'preserves a definition list' do
    document = reparse("T\n=\n\nterm\n   body\n")
    list = document.blocks.grep(Ceradoc::Rst::Model::DefinitionList).first
    expect(list.items.first.text).to eq('term')
    expect(list.items.first.definitions.first.blocks.first.text).to eq('body')
  end

  it 'preserves both table flavours with their header rows' do
    source = <<~RST
      T
      =

      +---+---+
      | a | b |
      +===+===+
      | c | d |
      +---+---+

      ===  ===
      e    f
      ===  ===
      g    h
      ===  ===
    RST
    document = reparse(source)
    tables = document.blocks.grep(Ceradoc::Rst::Model::Table)
    expect(tables.length).to eq(2)
    # CoreModel::Table does not distinguish the flavours, so both come back
    # as grid tables; the cell content and header counts are what survive.
    expect(tables.map(&:class)).to eq([Ceradoc::Rst::Model::GridTable] * 2)
    expect(tables.map { |t| t.rows.map { |row| row.cells.map(&:text) } })
      .to eq([[%w[a b], %w[c d]], [%w[e f], %w[g h]]])
    expect(tables.map(&:header_rows)).to eq([1, 1])
  end

  it 'preserves footnote and citation definitions and references' do
    document = reparse("T\n=\n\n.. [1] Note.\n.. [CIT] Cite.\n\nSee [1]_ and [CIT]_.\n")
    expect(document.blocks.grep(Ceradoc::Rst::Model::Footnote).first.label).to eq('1')
    expect(document.blocks.grep(Ceradoc::Rst::Model::Citation).first.label).to eq('CIT')
    paragraph = document.blocks.grep(Ceradoc::Rst::Model::Paragraph).first
    classes = paragraph.children.map(&:class)
    expect(classes).to include(Ceradoc::Rst::Model::FootnoteReference)
    expect(classes).to include(Ceradoc::Rst::Model::CitationReference)
  end

  it 'preserves a substitution definition and reference' do
    document = reparse("T\n=\n\n.. |sub| replace:: text\n\nUses |sub|.\n")
    definition = document.blocks.grep(Ceradoc::Rst::Model::SubstitutionDefinition).first
    expect(definition.name).to eq('sub')
    paragraph = document.blocks.grep(Ceradoc::Rst::Model::Paragraph).first
    expect(paragraph.children.map(&:class)).to include(Ceradoc::Rst::Model::SubstitutionReference)
  end

  it 'preserves an external target and a hyperlink reference' do
    document = reparse("T\n=\n\n.. _home: https://example.com\n\n`Example <https://example.org>`_\n")
    target = document.blocks.grep(Ceradoc::Rst::Model::Target).first
    expect(target.uri).to eq('https://example.com')
    paragraph = document.blocks.grep(Ceradoc::Rst::Model::Paragraph).first
    reference = paragraph.children.find { |c| c.is_a?(Ceradoc::Rst::Model::Reference) }
    expect(reference.target).to eq('https://example.org')
  end

  it 'preserves a block quote, a line block, a literal block and a doctest block' do
    source = <<~RST
      T
      =

      ----

         quoted

      | one
      | two

      Text::

         literal

      >>> 1
      1
    RST
    document = reparse(source)
    classes = document.blocks.map(&:class)
    expect(classes).to include(Ceradoc::Rst::Model::BlockQuote)
    expect(classes).to include(Ceradoc::Rst::Model::LineBlock)
    expect(classes).to include(Ceradoc::Rst::Model::LiteralBlock)
    expect(classes).to include(Ceradoc::Rst::Model::DoctestBlock)
  end

  # Constructs CoreModel has one node for come back as that node's RST
  # spelling: both table flavours are CoreModel::Table, a non-docinfo field
  # list is a CoreModel::DefinitionList, and an external target /
  # substitution definition travels through CoreModel::PassBlock as
  # verbatim source. An internal target disappears as a block: it becomes
  # the id of the block it anchors.
  def shape(document)
    Array(document.blocks).each_with_object([]) do |block, out|
      kind =
        case block
        when Ceradoc::Rst::Model::Table then :table
        when Ceradoc::Rst::Model::RawBlock then :verbatim
        when Ceradoc::Rst::Model::Target then :anchor
        when Ceradoc::Rst::Model::SubstitutionDefinition then :verbatim
        when Ceradoc::Rst::Model::FieldList then :definition_list
        when Ceradoc::Rst::Model::DefinitionList then :definition_list
        else block.class
        end
      out.push(kind) unless kind == :anchor
    end
  end

  it 'preserves the reference fixture construct for construct' do
    source = File.read(File.expand_path('../../fixtures/rst/document.rst', __dir__))
    before = Ceradoc::Rst.parse(source)
    after = Ceradoc::Rst.parse(roundtrip(source))

    expect(after.title.text).to eq(before.title.text)
    expect(shape(after)).to eq(shape(before))
    expect(shape(Ceradoc::Rst.parse(roundtrip(roundtrip(source))))).to eq(shape(after))
  end

  it 'is stable: a second round-trip reproduces the first' do
    source = File.read(File.expand_path('../../fixtures/rst/document.rst', __dir__))
    once = roundtrip(source)
    expect(roundtrip(once)).to eq(once)
  end
end
