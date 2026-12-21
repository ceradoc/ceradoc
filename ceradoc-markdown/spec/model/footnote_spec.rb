# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Markdown::Footnote do
  describe '.new' do
    it 'creates a footnote with id and content' do
      fn = described_class.new(id: '1', content: 'This is a footnote')

      expect(fn.id).to eq('1')
      expect(fn.content).to eq('This is a footnote')
    end
  end
end

RSpec.describe Ceradoc::Markdown::FootnoteReference do
  describe '.new' do
    it 'creates a footnote reference with id' do
      ref = described_class.new(id: 'fn')

      expect(ref.id).to eq('fn')
    end
  end

  describe 'serialization' do
    it 'serializes to Markdown format' do
      ref = described_class.new(id: '1')

      expect(Ceradoc::Markdown::Serializer.serialize(ref)).to eq('[^1]')
    end
  end
end

RSpec.describe 'Footnote Parsing' do
  describe 'footnote model transformation' do
    it 'transforms AST to Footnote model' do
      doc = Ceradoc::Markdown.parse("Some text\n\n[^fn]: A footnote\n")

      expect(doc.blocks).to be_an(Array)
      expect(doc.blocks.length).to eq(2)
      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::Paragraph)
      expect(doc.blocks.last).to be_a(Ceradoc::Markdown::Footnote)
      expect(doc.blocks.last.id).to eq('fn')
      expect(doc.blocks.last.content).to eq('A footnote')
    end

    it 'handles multiline footnote content' do
      doc = Ceradoc::Markdown.parse("[^fn]: First line\n    Second line\n")

      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::Footnote)
      expect(doc.blocks.first.content).to include('First line')
    end
  end
end
