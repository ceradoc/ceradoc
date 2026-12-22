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
end
