# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'ceradoc/latex'

RSpec.describe 'LaTeX lint rules' do
  def lint(text, name = 'doc.tex')
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      Ceradoc::Lint.run(path, format: :latex)
    end
  end

  let(:document) do
    <<~'TEX'
      \documentclass{article}
      \begin{document}
      \section{Intro}\label{sec:intro}
      See \ref{sec:intro} and \cite{knuth84}.
      \begin{figure}
      \caption{Cap}\label{fig:one}
      \end{figure}
      \end{document}
    TEX
  end

  it 'declares its rule set to the Context lint registry' do
    expect(Ceradoc::Lint.registry.rule_ids(:latex))
      .to contain_exactly('LATEX001', 'LATEX002', 'LATEX003')
  end

  it 'reports nothing for a document that resolves' do
    expect(lint(document)).to be_empty
  end

  describe Ceradoc::Latex::Lint::UndefinedReferences do
    it 'reports a \ref whose \label is nowhere in the document' do
      text = document.sub('\\ref{sec:intro}', '\\ref{sec:missing}')

      expect(lint(text).map(&:code)).to eq(%w[LATEX001])
      expect(lint(text).first.message).to include('sec:missing')
    end

    it 'resolves a \ref against a figure label' do
      text = document.sub('\\ref{sec:intro}', '\\ref{fig:one}')

      expect(lint(text)).to be_empty
    end

    it 'is a warning, so the document still builds' do
      text = document.sub('\\ref{sec:intro}', '\\ref{sec:missing}')

      expect(lint(text).map(&:severity)).to eq(%w[warning])
    end
  end

  describe Ceradoc::Latex::Lint::CitationKeys do
    it 'reports a \cite key the thebibliography environment does not define' do
      text = document.sub('\\cite{knuth84}', '\\cite{knuth84,k2}').sub(
        '\\end{document}', "\\begin{thebibliography}{9}\n\\bibitem{knuth84} D. Knuth.\n\\end{thebibliography}\n\\end{document}"
      )

      expect(lint(text).map(&:code)).to eq(%w[LATEX002])
      expect(lint(text).first.message).to include('k2')
    end

    it 'reads a key behind an optional \bibitem argument' do
      text = document.sub('\\cite{knuth84}', '\\cite{knuth84}').sub(
        '\\end{document}', "\\begin{thebibliography}{9}\n\\bibitem[Knuth]{knuth84} D. Knuth.\n\\end{thebibliography}\n\\end{document}"
      )

      expect(lint(text)).to be_empty
    end

    it 'stays silent when the bibliography is an external .bib' do
      # The keys live outside the file, so the rule has nothing to read.
      text = document.sub('\\end{document}', "\\bibliography{refs}\n\\end{document}")

      expect(lint(text)).to be_empty
    end
  end

  describe Ceradoc::Latex::Lint::FloatPlacement do
    it 'reports a float nested inside a float' do
      text = document.sub('\\caption{Cap}\\label{fig:one}',
                          "\\begin{figure}\n\\caption{inner}\n\\end{figure}\n\\caption{Cap}")

      expect(lint(text).map(&:code)).to eq(%w[LATEX003])
    end

    it 'is an error: LaTeX refuses to typeset a float in a float' do
      text = document.sub('\\caption{Cap}\\label{fig:one}',
                          "\\begin{figure}\n\\caption{inner}\n\\end{figure}")

      expect(lint(text).map(&:severity)).to eq(%w[error])
    end

    it 'accepts sibling floats' do
      text = document.sub('\\end{document}',
                          "\\begin{figure}\n\\caption{two}\n\\end{figure}\n\\end{document}")

      expect(lint(text)).to be_empty
    end
  end
end
