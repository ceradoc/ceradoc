# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/latex'

RSpec.describe Ceradoc::Formatter::Latex do
  let(:formatter) { described_class.new }
  let(:fixture_paths) do
    Dir[File.expand_path('../../fixtures/latex/*.tex', __dir__)]
  end
  let(:fixture) { File.read(fixture_paths.first) }

  it 'is reached through the formatter framework' do
    expect(Ceradoc::Formatter.for_format(:latex)).to eq(described_class)
    expect(Ceradoc::Formatter.for_format('tex')).to eq(described_class)
  end

  it 'is the format module own formatter' do
    expect(Ceradoc::Latex.format(fixture)).to eq(formatter.call(fixture))
  end

  describe 'idempotence' do
    it 'is a fixed point on every LaTeX fixture' do
      fixture_paths.each do |path|
        once = formatter.call(File.read(path))
        expect(formatter.call(once)).to eq(once), "not a fixed point: #{path}"
      end
    end

    it 'is a fixed point where raw serialization drifts' do
      text = "\\begin{document}\n\\begin{figure}\n\n  \n\\caption{C}\\label{f}\n\\end{figure}\n\\end{document}\n"
      once = formatter.call(text)

      # The serializer alone is not stable here; the layout policy is what
      # makes `fmt` a fixed point.
      expect(formatter.call(once)).to eq(once)
      expect(once).not_to eq(Ceradoc::Latex.serialize(Ceradoc::Latex.parse(once)))
    end
  end

  describe 'the layout policy' do
    it 'collapses a run of blank lines between blocks to one' do
      formatted = formatter.call("\\begin{document}\n\n\n\na\n\n\n\nb\n\\end{document}\n")

      expect(formatted).to eq("\\begin{document}\n\na\n\nb\n\n\\end{document}\n")
    end

    it 'ends the file with exactly one newline' do
      expect(formatter.call("\\begin{document}\na\n\\end{document}\n\n\n\n")).to eq(
        "\\begin{document}\n\na\n\n\\end{document}\n"
      )
    end

    it 'keeps the blank lines inside a verbatim environment' do
      formatted = formatter.call("\\begin{document}\n\\begin{verbatim}\na\n\n\nb\n\\end{verbatim}\n\\end{document}\n")

      expect(formatted).to include("a\n\n\nb\n")
    end

    it 'keeps the blank lines inside a lstlisting environment' do
      formatted = formatter.call("\\begin{document}\n\\begin{lstlisting}\na\n\n\nb\n\\end{lstlisting}\n\\end{document}\n")

      expect(formatted).to include("a\n\n\nb\n")
    end
  end

  describe 'meaning preservation' do
    # The layout policy is the formatter's whole contribution, so this is the
    # assertion that isolates it: beyond what the serializer's canonical
    # output already does, formatting changes no model.
    it 'changes no model beyond what serialization already does' do
      fixture_paths.each do |path|
        text = File.read(path)
        canonical = Ceradoc::Latex.serialize(Ceradoc::Latex.parse(text))
        expect(Ceradoc::Latex.parse(formatter.call(text))).to eq(Ceradoc::Latex.parse(canonical)),
                                                              "the layout changed the model: #{path}"
      end
    end

    it 'parses the formatted canonical text back to the same model' do
      once = formatter.call(fixture)

      expect(Ceradoc::Latex.parse(formatter.call(once))).to eq(Ceradoc::Latex.parse(once))
    end
  end

  describe 'format(model)' do
    it 'serializes a format model directly' do
      expect(formatter.format(Ceradoc::Latex.parse(fixture))).to eq(formatter.call(fixture))
    end
  end
end
