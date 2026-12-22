# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe Ceradoc::ResolveSnippets do
  def snippet_table(*sources)
    cells = sources.map do |source|
      Ceradoc::CoreModel::EmbeddedContent.new(source: source)
    end
    Ceradoc::CoreModel::DocumentElement.new(
      children: [
        Ceradoc::CoreModel::Table.new(rows: [
                                        Ceradoc::CoreModel::TableRow.new(cells: [
                                                                           Ceradoc::CoreModel::TableCell.new(style: 'asciidoc', children: cells)
                                                                         ])
                                      ])
      ]
    )
  end

  it 'resolves multiple typed snippets into a table cell in order' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'one.adoc'), "First paragraph.\n\n* item one\n")
      File.write(File.join(dir, 'two.md'), "# Second\n\nMarkdown body.\n")
      document = snippet_table('one.adoc', 'two.md')

      resolved = described_class.call(document, base_dir: dir)
      cell = resolved.children.first.rows.first.cells.first

      expect(cell.children.map(&:class)).to eq([
                                                 Ceradoc::CoreModel::ParagraphBlock,
                                                 Ceradoc::CoreModel::ListBlock,
                                                 Ceradoc::CoreModel::SectionElement,
                                                 Ceradoc::CoreModel::ParagraphBlock
                                               ])
      expect(cell.children[2].title).to eq('Second')
    end
  end

  it 'leaves the input document untouched' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'one.adoc'), "Body.\n")
      document = snippet_table('one.adoc')
      original = document.children.first.rows.first.cells.first.children

      resolved = described_class.call(document, base_dir: dir)

      expect(document.children.first.rows.first.cells.first.children).to equal(original)
      expect(original.first).to be_a(Ceradoc::CoreModel::EmbeddedContent)
      expect(resolved.children.first.rows.first.cells.first.children.first)
        .to be_a(Ceradoc::CoreModel::ParagraphBlock)
    end
  end

  it 'emits a typed diagnostic for a missing snippet when diagnostics are supplied' do
    Dir.mktmpdir do |dir|
      diagnostics = []
      resolved = described_class.call(snippet_table('missing.adoc'), base_dir: dir,
                                                                     diagnostics: diagnostics)
      cell = resolved.children.first.rows.first.cells.first
      expect(diagnostics.map(&:code)).to eq(['INC011'])
      expect(cell.children.first).to be_a(Ceradoc::CoreModel::EmbeddedContent)
    end
  end

  it 'raises a typed include error when a snippet is missing and no diagnostics are supplied' do
    Dir.mktmpdir do |dir|
      expect { described_class.call(snippet_table('missing.adoc'), base_dir: dir) }
        .to raise_error(Ceradoc::IncludeNotFoundError, /missing\.adoc/)
    end
  end

  it 'applies typed snippet selectors and format overrides' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'part.txt'), "// tag::body[]\n* From snippet\n// end::body[]\n")
      options = Ceradoc::CoreModel::IncludeOptions.from_hash('tags' => 'body')
      document = Ceradoc::CoreModel::DocumentElement.new(
        children: [
          Ceradoc::CoreModel::EmbeddedContent.new(source: 'part.txt', format: 'asciidoc',
                                                  options: options)
        ]
      )
      resolved = described_class.call(document, base_dir: dir)
      expect(resolved.children.first).to be_a(Ceradoc::CoreModel::ListBlock)
    end
  end

  it 'allows a typed embedded snippet in a table cell to be serialized after resolution' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'one.adoc'), "Cell body.\n")
      resolved = described_class.call(snippet_table('one.adoc'), base_dir: dir)
      output = Ceradoc.serialize(resolved, to: :asciidoc)
      expect(output).to include('Cell body.')
    end
  end
end
