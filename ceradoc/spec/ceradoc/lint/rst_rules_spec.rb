# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'ceradoc/rst'

RSpec.describe 'reStructuredText lint rules' do
  def lint(text, name = 'doc.rst')
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      Ceradoc::Lint.run(path, format: :rst)
    end
  end

  it 'declares its rule set to the Context lint registry' do
    expect(Ceradoc::Lint.registry.rule_ids(:rst))
      .to contain_exactly('RST001', 'RST002', 'RST003', 'RST004')
  end

  describe Ceradoc::Rst::Lint::DirectiveArguments do
    it 'reports a directive that requires an argument and has none' do
      diagnostics = lint("Title\n=====\n\n.. figure::\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST001])
      expect(diagnostics.first.message).to eq('.. figure:: requires an argument')
    end

    it 'reports an argument on a directive that takes none' do
      diagnostics = lint("Title\n=====\n\n.. transition:: nope\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST001])
      expect(diagnostics.first.message).to include('.. transition:: takes no argument')
    end

    it 'accepts an optional argument on an admonition' do
      expect(lint("Title\n=====\n\n.. note:: a title\n")).to be_empty
    end

    it 'is a warning: docutils drops the directive but builds the rest' do
      expect(lint("Title\n=====\n\n.. figure::\n").map(&:severity)).to eq(%w[warning])
    end
  end

  describe Ceradoc::Rst::Lint::DirectiveOptions do
    it 'reports an option the directive does not accept' do
      diagnostics = lint("Title\n=====\n\n.. image:: a.png\n   :bogus: 1\n   :width: 3cm\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST002])
      expect(diagnostics.first.message).to eq('.. image:: has no :bogus: option')
    end

    it 'accepts the common options on every directive' do
      expect(lint("Title\n=====\n\n.. image:: a.png\n   :class: wide\n   :name: fig\n")).to be_empty
    end

    it 'skips a directive outside the table rather than guessing' do
      expect(lint("Title\n=====\n\n.. my-extension:: x\n   :anything: 1\n")).to be_empty
    end
  end

  describe Ceradoc::Rst::Lint::TitleAdornment do
    it 'reports a section styled with the document title own adornment' do
      diagnostics = lint("=======\nTitle\n=======\n\nA\n===\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST003])
      expect(diagnostics.first.message).to include('reuses the document title')
    end

    it 'accepts a document whose sections each have their own adornment' do
      expect(lint("=======\nTitle\n=======\n\nA\n---\n\nB\n~~~\n")).to be_empty
    end

    it 'is a warning: docutils builds the document with an ambiguous outline' do
      expect(lint("=======\nTitle\n=======\n\nA\n===\n").map(&:severity)).to eq(%w[warning])
    end
  end

  describe Ceradoc::Rst::Lint::Substitutions do
    it 'reports a substitution reference with no definition' do
      diagnostics = lint("Title\n=====\n\nUses |undef|.\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST004])
      expect(diagnostics.first.message).to eq('|undef| has no .. |undef| definition')
    end

    it 'reports a name defined twice, once' do
      diagnostics = lint("Title\n=====\n\n.. |sub| replace:: one\n.. |sub| replace:: two\n\n|sub|\n")

      expect(diagnostics.map(&:code)).to eq(%w[RST004])
      expect(diagnostics.first.message).to eq('|sub| is defined 2 times')
    end

    it 'accepts a definition and its uses' do
      expect(lint("Title\n=====\n\n.. |sub| replace:: one\n\nUses |sub| twice: |sub|.\n")).to be_empty
    end
  end
end
