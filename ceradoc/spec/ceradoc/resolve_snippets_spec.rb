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
      expect(output).to include('a|')
      expect(output).to include('Cell body.')
    end
  end

  it 'resolves nested includes relative to the snippet file' do
    Dir.mktmpdir do |dir|
      snippets = File.join(dir, 'snippets')
      Dir.mkdir(snippets)
      File.write(File.join(snippets, 'one.adoc'), "include::fragment.adoc[]\n")
      File.write(File.join(snippets, 'fragment.adoc'), "Nested include body.\n")
      resolved = described_class.call(snippet_table('snippets/one.adoc'), base_dir: dir)
      cell = resolved.children.first.rows.first.cells.first
      expect(cell.children.first).to be_a(Ceradoc::CoreModel::ParagraphBlock)
      expect(cell.children.first.content).to include('Nested include body.')
    end
  end

  it 'raises a typed cycle error for cyclic nested includes' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'a.adoc'), "include::b.adoc[]\n")
      File.write(File.join(dir, 'b.adoc'), "include::a.adoc[]\n")
      expect { described_class.call(snippet_table('a.adoc'), base_dir: dir) }
        .to raise_error(Ceradoc::CircularIncludeError)
    end
  end

  it 'reports cyclic nested includes through typed diagnostics when supplied' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'a.adoc'), "include::b.adoc[]\n")
      File.write(File.join(dir, 'b.adoc'), "include::a.adoc[]\n")
      diagnostics = []
      described_class.call(snippet_table('a.adoc'), base_dir: dir, diagnostics: diagnostics)
      expect(diagnostics.map(&:code)).to include('INC011')
    end
  end

  it 'applies a typed fragment selector to the snippet source' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'tagged.adoc'),
                 "ignored\n// tag::body[]\nFragment body.\n// end::body[]\n")
      document = Ceradoc::CoreModel::DocumentElement.new(
        children: [Ceradoc::CoreModel::EmbeddedContent.new(source: 'tagged.adoc', fragment: 'body')]
      )
      resolved = described_class.call(document, base_dir: dir)
      expect(resolved.children.first).to be_a(Ceradoc::CoreModel::ParagraphBlock)
      expect(resolved.children.first.content).to include('Fragment body.')
    end
  end

  it 'leaves cross-references resolvable against the outermost document' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'snippet.adoc'), "See <<outer-sec>>.\n")
      outer = Ceradoc::CoreModel::DocumentElement.new(
        children: [
          Ceradoc::CoreModel::SectionElement.new(
            id: 'outer-sec', title: 'Outer', level: 1, children: []
          ),
          *snippet_table('snippet.adoc').children
        ]
      )
      resolved = described_class.call(outer, base_dir: dir)
      xref = find_node(resolved, Ceradoc::CoreModel::CrossReferenceElement)
      expect(xref).not_to be_nil
      expect(xref.target).to eq('outer-sec')

      expect do
        Ceradoc.resolve_references(
          resolved,
          catalog: Ceradoc::Reference::Catalog::Local.from_doc(resolved),
          presentation: Ceradoc::Reference::Presentation::SingleDocument.new,
          missing: :error
        )
      end.not_to raise_error
    end
  end

  it 'renders nested tables, lists and source blocks into HTML and DOCX cells' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'rich.adoc'), <<~ADOC)
        * item one

        |===
        | A | B
        |===

        ----
        code line
        ----
      ADOC
      resolved = described_class.call(snippet_table('rich.adoc'), base_dir: dir)
      cell = resolved.children.first.rows.first.cells.first
      expect(cell.children.map(&:class))
        .to include(Ceradoc::CoreModel::ListBlock, Ceradoc::CoreModel::Table,
                    Ceradoc::CoreModel::SourceBlock)

      html = Ceradoc.serialize(resolved, to: :html)
      expect(html).to include('item one')
      expect(html).to include('code line')
      expect(html).to include('<td>')

      docx_xml = Ceradoc.serialize(resolved, to: :docx).to_xml
      expect(docx_xml).to include('item one')
      expect(docx_xml).to include('code line')
    end
  end

  it 'raises an explicit unsupported-policy error for nested Markdown table cells' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'rich.adoc'), "Paragraph.\n\n* item one\n")
      resolved = described_class.call(snippet_table('rich.adoc'), base_dir: dir)
      diagnostics = []
      expect do
        Ceradoc.serialize(resolved, to: :markdown, diagnostics: diagnostics)
      end.to raise_error(Ceradoc::Markdown::Errors::UnsupportedFeatureError, /MDTBL001/)
      expect(diagnostics.map(&:code)).to include('MDTBL001')
    end
  end

  def find_node(node, klass, seen = {}.compare_by_identity)
    return nil unless node.is_a?(Ceradoc::CoreModel::Base)
    return nil if seen[node]

    seen[node] = true
    return node if node.is_a?(klass)

    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each do |item|
        found = find_node(item, klass, seen)
        return found if found
      end
    end
    nil
  end
end
