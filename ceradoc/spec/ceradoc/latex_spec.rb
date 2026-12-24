# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe Ceradoc::Latex do
  let(:fixture_dir) { File.expand_path('../fixtures/latex', __dir__) }
  let(:source) do
    <<~TEX
      \\documentclass{article}
      \\title{Test Document}
      \\author{Alice}
      \\begin{document}
      \\section{Introduction}
      Hello \\textbf{world} and \\emph{friends}. See \\ref{sec:next}.

      \\begin{itemize}
      \\item First item
      \\item Second item
      \\end{itemize}

      Math: $E = mc^2$.
      \\end{document}
    TEX
  end

  def deep_find(node, klass, seen = {}.compare_by_identity)
    return nil unless node.is_a?(Ceradoc::CoreModel::Base)
    return nil if seen[node]

    seen[node] = true
    return node if node.is_a?(klass)

    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each do |item|
        found = deep_find(item, klass, seen)
        return found if found
      end
    end
    nil
  end

  it 'parses through the sealed PARG artifact into the typed LaTeX model' do
    expect(File).to exist(described_class::Parser::ARTIFACT_PATH)
    model = described_class.parse(source)
    expect(model).to be_a(Ceradoc::Latex::Model::Document)
    expect(model.title).to eq('Test Document')
    expect(model.blocks.map(&:type)).to include('section', 'paragraph', 'unordered_list')
    math_paragraph = model.blocks.reverse.find do |block|
      block.inlines.any? { |inline| inline.type == 'math' }
    end
    expect(math_paragraph).not_to be_nil
  end

  it 'lifts the LaTeX model to CoreModel through the generic hub' do
    core = Ceradoc.parse(source, format: :latex)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.title).to eq('Test Document')
    expect(core.children.first).to be_a(Ceradoc::CoreModel::SectionElement)
    expect(core.children.first.title).to eq('Introduction')
  end

  it 'routes conversion through CoreModel rather than a LaTeX-specific target path' do
    output = Ceradoc.convert(source, from: :latex, to: :asciidoc)
    expect(output).to include('= Test Document')
    expect(output).to include('== Introduction')
    expect(output).to include('* First item')
    expect(output).to include('world')
  end

  it 'serializes back to LaTeX from the model' do
    output = described_class.serialize(described_class.parse(source))
    expect(output).to include('\\title{Test Document}')
    expect(output).to include('\\section{Introduction}')
    expect(output).to include('\\begin{itemize}')
  end

  it 'parses optional metadata arguments and display math delimiters' do
    tex = <<~TEX
      \\documentclass[12pt]{article}
      \\title[short]{Long Title}
      \\begin{document}
      \\section[Short]{Long Section}
      First line\\\\second line.

      \\[x^2 + y^2 = 1\\]
      Inline \\(a + b\\) math.
      \\end{document}
    TEX
    model = described_class.parse(tex)
    expect(model.documentclass).to eq('article')
    expect(model.title).to eq('Long Title')
    expect(model.blocks.first.title).to eq('Long Section')
    expect(model.blocks.map(&:type)).to include('math')
    paragraph = model.blocks.find { |block| block.type == 'paragraph' && block.inlines.any? { |i| i.type == 'math' } }
    expect(paragraph).not_to be_nil
    linebreak = model.blocks.find { |block| block.type == 'paragraph' && block.inlines.any? { |i| i.type == 'linebreak' } }
    expect(linebreak).not_to be_nil
    serialized = described_class.serialize(model)
    expect(serialized).to include('\\\\')
  end

  it 'emits a figure environment once without duplicating its image' do
    tex = <<~TEX
      \\begin{document}
      \\begin{figure}
      \\includegraphics{plot.png}
      \\end{figure}
      \\end{document}
    TEX
    model = described_class.parse(tex)
    images = model.blocks.flat_map { |block| [block] + Array(block.blocks) }
                  .select { |block| block.type == 'image' }
    expect(images.length).to eq(1)
    core = described_class.to_core(model)
    expect(core.children.grep(Ceradoc::CoreModel::Image).length).to eq(1)
  end

  it 'parses article and report fixtures into the typed LaTeX model' do
    article = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    table = article.blocks.find { |block| block.type == 'table' }
    expect(table.rows.map { |row| row.cells.map(&:content) })
      .to eq([%w[Name Value], %w[Alpha 1], %w[Beta 2]])
    figure = article.blocks.find { |block| block.type == 'figure' }
    expect(figure.caption).to eq('Plot caption')
    expect(figure.label).to eq('fig:plot')
    paragraph = article.blocks.find do |block|
      block.type == 'paragraph' && block.inlines.any? { |i| i.type == 'xref' }
    end
    expect(paragraph).not_to be_nil
    expect(paragraph.inlines.map(&:type)).to include('xref', 'citation', 'link')

    report = described_class.parse_file(File.join(fixture_dir, 'report.tex'))
    expect(report.title).to eq('Report Fixture')
    expect(report.blocks.map(&:type))
      .to include('section', 'ordered_list', 'quote', 'verbatim', 'paragraph')
  end

  it 'lifts article fixtures to CoreModel with typed tables, figures and references' do
    core = Ceradoc.parse_file(File.join(fixture_dir, 'article.tex'), format: :latex)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.title).to eq('Article Fixture')

    table = deep_find(core, Ceradoc::CoreModel::Table)
    expect(table).not_to be_nil
    expect(table.rows.first.cells.map(&:content)).to eq(%w[Name Value])

    image = deep_find(core, Ceradoc::CoreModel::Image)
    expect(image.caption).to eq('Plot caption')
    expect(image.id).to eq('fig:plot')

    xref = deep_find(core, Ceradoc::CoreModel::CrossReferenceElement)
    expect(xref.target).to eq('sec:methods')
    expect(deep_find(core, Ceradoc::CoreModel::LinkElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::Footnote)).not_to be_nil

    asciidoc = Ceradoc.convert(File.read(File.join(fixture_dir, 'article.tex')),
                               from: :latex, to: :asciidoc)
    expect(asciidoc).to include('= Article Fixture')
    expect(asciidoc).to include('== Introduction')
    expect(asciidoc).to include('First item')
    expect(asciidoc).to include('Alpha')
  end

  it 'round-trips typed tables and figure captions through the model' do
    article = described_class.parse_file(File.join(fixture_dir, 'article.tex'))
    reparsed = described_class.parse(described_class.serialize(article))
    table = reparsed.blocks.find { |block| block.type == 'table' }
    expect(table.rows.map { |row| row.cells.map(&:content) })
      .to eq([%w[Name Value], %w[Alpha 1], %w[Beta 2]])
    figure = reparsed.blocks.find { |block| block.type == 'figure' }
    expect(figure.caption).to eq('Plot caption')
    expect(figure.label).to eq('fig:plot')
  end

  it 'preserves unsupported commands and environments as raw nodes' do
    tex = <<~'TEX'
      \begin{document}
      \unknowncmd{x} text.

      \begin{mystery}inner text\end{mystery}
      \end{document}
    TEX
    model = described_class.parse(tex)
    paragraph = model.blocks.find { |block| block.type == 'paragraph' }
    expect(paragraph.inlines.map(&:type)).to include('raw')
    raw_env = model.blocks.find { |block| block.type == 'raw_environment' }
    expect(raw_env.title).to eq('mystery')

    serialized = described_class.serialize(model)
    expect(serialized).to include('\unknowncmd{x}')
    expect(serialized).to include('\begin{mystery}')

    core = described_class.to_core(model)
    expect(deep_find(core, Ceradoc::CoreModel::RawInlineElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::PassBlock)).not_to be_nil
  end

  it 'keeps the sealed PARG artifact in sync with the grammar source' do
    skip 'native extension unavailable' unless Ceradoc::Native.available?

    compiled = JSON.parse(
      Ceradoc::Native.compile_artifact(File.read(described_class::Parser::SOURCE_PATH), nil)
    )
    committed = JSON.parse(File.read(described_class::Parser::ARTIFACT_PATH))
    expect(compiled['semantics_hash']).to eq(committed['semantics_hash'])
    expect(compiled['source_hash']).to eq(committed['source_hash'])
  end
end
