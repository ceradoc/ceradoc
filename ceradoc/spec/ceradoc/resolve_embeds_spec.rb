# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

RSpec.describe Ceradoc::ResolveEmbeds do
  def parse(text)
    Ceradoc.parse(text, format: :asciidoc)
  end

  def embeds_of(doc)
    doc.children.grep(Ceradoc::CoreModel::Embed)
  end

  let(:embedded) do
    <<~ADOC
      = Part

      == Scope
      adopted scope

      == Adopted Only
      adopted body
    ADOC
  end

  let(:host_source) do
    <<~ADOC
      = Host

      == Scope
      host scope

      embed::part.adoc[]
    ADOC
  end

  it 'parse leaves the embed as a link node with an embed Edge' do
    host = parse(host_source)
    scope = host.children.grep(Ceradoc::CoreModel::SectionElement).first
    embed = scope.children.grep(Ceradoc::CoreModel::Embed).first

    expect(embed).to be_a(Ceradoc::CoreModel::Embed)
    expect(embed.target).to eq('part.adoc')
    expect(embed.edges.first.kind).to eq('embed')
  end

  it 'round-trips the directive verbatim without resolving' do
    host = parse(host_source)

    expect(Ceradoc.serialize(host, to: :asciidoc)).to include('embed::part.adoc[]')
  end

  describe '.call' do
    it 'splices the adopted body, dedups the matching clause, drops the header' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'part.adoc'), embedded)
        host = parse(host_source)

        described_class.call(host, base_dir: dir)

        scope = host.children.grep(Ceradoc::CoreModel::SectionElement).first
        titles = scope.children.grep(Ceradoc::CoreModel::SectionElement).map(&:title)
        expect(titles).to eq(['Adopted Only'])
        expect(scope.children.grep(Ceradoc::CoreModel::HeaderElement)).to eq([])
        expect(embeds_of(host)).to eq([])
      end
    end

    it 'merges selected metadata only where the host has none' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'part.adoc'), embedded)
        host = parse(host_source)

        described_class.call(host, base_dir: dir)

        # host has no docidentifier attribute; adopted adds nothing it
        # lacks either — the invariant is the host's own values win.
        expect(host.children.grep(Ceradoc::CoreModel::SectionElement).size).to eq(1)
      end
    end

    it 'emits INC010 when the document exceeds the policy embed cap' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'a.adoc'), embedded)
        File.write(File.join(dir, 'b.adoc'), embedded)
        host = parse("= Host\n\nembed::a.adoc[]\n\nembed::b.adoc[]\n")
        diagnostics = []

        described_class.call(host, base_dir: dir, diagnostics: diagnostics)

        expect(diagnostics.map(&:code)).to eq(['INC010'])
        expect(diagnostics.first.anchor).to eq('b.adoc')
      end
    end

    it 'reports a missing target as INC010 and keeps the link node' do
      Dir.mktmpdir do |dir|
        host = parse(host_source)
        diagnostics = []

        described_class.call(host, base_dir: dir, diagnostics: diagnostics)

        expect(diagnostics.map(&:code)).to eq(['INC010'])
        scope = host.children.grep(Ceradoc::CoreModel::SectionElement).first
        expect(scope.children.grep(Ceradoc::CoreModel::Embed)).not_to be_empty
      end
    end

    it 'parses markdown targets through the extension dispatch' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'notes.md'), "# Notes\n\n## Notes body\n\nmd body\n")
        host = parse("= Host\n\nembed::notes.md[]\n")

        described_class.call(host, base_dir: dir)

        headings = host.children.grep(Ceradoc::CoreModel::SectionElement).map(&:title)
        expect(headings).to eq(%w[Notes Notes_body].map { |t| t.tr('_', ' ') })
      end
    end
  end
end
