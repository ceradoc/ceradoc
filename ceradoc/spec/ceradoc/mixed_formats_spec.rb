# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe 'mixed-format parsing' do
  def parse(text, format)
    Ceradoc.parse(text, format: format)
  end

  def all_text(node)
    case node
    when Ceradoc::CoreModel::TextContent then node.text.to_s
    when Ceradoc::CoreModel::Base
      parts = []
      parts << node.content.to_s if node.is_a?(Ceradoc::CoreModel::Block) && node.content
      parts << all_text(node.children) if node.is_a?(Ceradoc::CoreModel::HasChildren)
      parts << all_text(node.items) if node.is_a?(Ceradoc::CoreModel::ListBlock)
      parts.join
    when Array then node.map { |item| all_text(item) }.join
    else ''
    end
  end

  it 'parses include and embed directives in a Markdown host' do
    core = parse("include::part.adoc[]\n\nembed::notes.md[]\n", :markdown)
    links = core.children.grep(Ceradoc::CoreModel::Include)
    embeds = core.children.grep(Ceradoc::CoreModel::Embed)

    expect(links.first.target).to eq('part.adoc')
    expect(embeds.first.target).to eq('notes.md')
  end

  it 'leaves directive-looking lines inside fenced code as Markdown' do
    core = parse("```\ninclude::part.adoc[]\n```\n", :markdown)
    expect(core.children.grep(Ceradoc::CoreModel::Include)).to be_empty
  end

  it 'resolves a Markdown include targeting AsciiDoc without host reinterpretation' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'part.adoc'), "== Heading\n\nSome *bold* text.\n")
      core = parse("include::part.adoc[]\n", :markdown)
      resolved = Ceradoc.resolve_includes(core, base_dir: dir)

      section = resolved.children.grep(Ceradoc::CoreModel::SectionElement).first
      expect(section).not_to be_nil
      expect(section.title).to eq('Heading')
      expect(all_text(resolved)).to include('Some bold text.')
    end
  end

  it 'resolves a Markdown embed targeting AsciiDoc' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'part.adoc'), "= Part\n\n== Body\n\nEmbedded.\n")
      core = parse("embed::part.adoc[]\n", :markdown)
      Ceradoc.resolve_embeds(core, base_dir: dir)

      expect(core.children.map(&:class)).to include(Ceradoc::CoreModel::SectionElement)
    end
  end

  it 'uses the longest registered extension for linked CHAM names' do
    expect(Ceradoc.detect_format('text.cham.md')).to eq(:cham)
    expect(Ceradoc.detect_format('text.cham.adoc')).to eq(:cham)
    expect(Ceradoc.detect_format('doc.adoc')).to eq(:asciidoc)
  end

  it 'records embed targets in the source graph' do
    base = File.expand_path('/tmp')
    graph = Ceradoc::SourceGraph::IncludeEdges.targets(
      parse("include::a.adoc[]\n\nembed::b.md[]\n", :markdown), base_dir: base
    )
    expect(graph).to eq([File.expand_path('a.adoc', base), File.expand_path('b.md', base)])
  end

  it 'builds a typed information graph with source provenance and edges' do
    core = parse("include::x.md[]\n\n== Section\n\nBody.\n", :asciidoc)
    graph = Ceradoc.information_graph(core, source_format: :asciidoc, source_document: 'doc.adoc')

    include_node = graph.nodes.find { |node| node.kind == 'Include' }
    expect(include_node).not_to be_nil
    expect(include_node.source_format).to eq('asciidoc')
    expect(graph.edges.map(&:kind)).to include('include')
    expect(graph.outgoing(include_node.node_id).map(&:kind)).to eq(['include'])
  end

  it 'resolves an AsciiDoc include targeting a Markdown fragment' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'part.md'), "# Heading\n\nSome **bold** text.\n")
      core = parse("include::part.md[]\n", :asciidoc)
      resolved = Ceradoc.resolve_includes(core, base_dir: dir)

      section = resolved.children.grep(Ceradoc::CoreModel::SectionElement).first
      expect(section).not_to be_nil
      expect(section.title).to eq('Heading')
      expect(Ceradoc.serialize(resolved, to: :asciidoc)).to include('Some *bold* text.')
    end
  end

  it 'resolves an AsciiDoc embed targeting a Markdown document' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'notes.md'), "# Notes\n\nEmbedded markdown.\n")
      core = parse("embed::notes.md[]\n", :asciidoc)
      resolved = Ceradoc.resolve_embeds(core, base_dir: dir)

      expect(all_text(resolved)).to include('Embedded markdown.')
    end
  end

  it 'preserves include and embed directives when serializing each source file' do
    markdown_core = parse("include::part.adoc[lines=1..2]\n\nembed::notes.md[]\n", :markdown)
    markdown = Ceradoc.serialize(markdown_core, to: :markdown)
    expect(markdown).to include('include::part.adoc[lines=1..2]')
    expect(markdown).to include('embed::notes.md[]')

    asciidoc_core = parse("include::part.md[]\n\nembed::notes.md[]\n", :asciidoc)
    asciidoc = Ceradoc.serialize(asciidoc_core, to: :asciidoc)
    expect(asciidoc).to include('include::part.md[]')
    expect(asciidoc).to include('embed::notes.md[]')
  end

  it 'resolves nested mixed-format include chains without host reinterpretation' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'middle.adoc'), "include::leaf.md[]\n")
      File.write(File.join(dir, 'leaf.md'), "Leaf markdown body.\n")
      core = parse("include::middle.adoc[]\n", :markdown)
      resolved = Ceradoc.resolve_includes(core, base_dir: dir)
      expect(all_text(resolved)).to include('Leaf markdown body.')
    end
  end

  it 'resolves multiple includes per container and leaves the input immutable' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'a.adoc'), "First part.\n")
      File.write(File.join(dir, 'b.adoc'), "Second part.\n")
      core = parse("include::a.adoc[]\n\ninclude::b.adoc[]\n", :asciidoc)
      original = core.children

      resolved = Ceradoc.resolve_includes(core, base_dir: dir)
      text = all_text(resolved)
      expect(text).to include('First part.', 'Second part.')
      expect(core.children).to equal(original)
      expect(core.children.grep(Ceradoc::CoreModel::Include).length).to eq(2)
    end
  end

  it 'emits INC004 when the include depth cap is reached' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'a.adoc'), "include::b.adoc[]\n")
      File.write(File.join(dir, 'b.adoc'), "include::c.adoc[]\n")
      File.write(File.join(dir, 'c.adoc'), "Leaf.\n")
      core = parse("include::a.adoc[]\n", :asciidoc)
      diagnostics = []
      expect do
        Ceradoc.resolve_includes(core, base_dir: dir, max_depth: 1, diagnostics: diagnostics)
      end.to raise_error(Ceradoc::IncludeDepthExceededError)
      expect(diagnostics.map(&:code)).to include('INC004')
    end
  end

  it 'exposes graph queries and catalog edge resolution' do
    core = parse("[[sec]]\n== Section\n\nSee <<sec>>.\n", :asciidoc)
    graph = Ceradoc.information_graph(core, source_format: :asciidoc)

    expect(graph.nodes_of_kind('SectionElement').map(&:node_id)).to include('sec')
    expect(graph.find('sec')).not_to be_nil
    xref = graph.nodes_of_kind('CrossReferenceElement').first
    expect(xref).not_to be_nil
    navigation = graph.outgoing(xref.node_id).find { |edge| edge.kind == 'navigation' }
    expect(navigation).not_to be_nil

    catalog = Ceradoc::Reference::Catalog::Local.from_doc(core)
    result = graph.resolve_edge(navigation, catalog: catalog, missing: :error)
    expect(result).to be_a(Ceradoc::Reference::Result::Resolved)
    expect(result.target).to be_a(Ceradoc::CoreModel::SectionElement)
    expect(result.target.id).to eq('sec')
  end

  it 'tracks embed targets in SourceGraph staleness' do
    Dir.mktmpdir do |dir|
      host = File.join(dir, 'host.adoc')
      target = File.join(dir, 'part.md')
      File.write(host, "= Host\n\nembed::part.md[]\n")
      File.write(target, "# Part\n\nbody\n")
      sidecar = Ceradoc::SourceGraph::Sidecar.new(File.join(dir, 'cache'))
      graph = Ceradoc::SourceGraph.build([host], sidecar: sidecar)
      graph.materialize(graph.node(host))

      expect(graph.edges(host)).to include(File.expand_path(target))
      expect(graph.reparse_set(target)).to include(File.expand_path(host))

      File.write(target, "# Part\n\nchanged body\n")
      stale = graph.stale_nodes.map(&:path)
      expect(stale).to include(File.expand_path(host))
    end
  end
end
