# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Latex do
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
end
