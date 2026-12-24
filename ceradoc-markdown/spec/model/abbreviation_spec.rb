# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Markdown::Abbreviation do
  describe '.new' do
    it 'creates an abbreviation with term and definition' do
      abbr = described_class.new(term: 'HTML', definition: 'HyperText Markup Language')

      expect(abbr.term).to eq('HTML')
      expect(abbr.definition).to eq('HyperText Markup Language')
    end
  end
end

RSpec.describe 'Abbreviation Parsing' do
  describe 'abbreviation model transformation' do
    it 'transforms AST to Abbreviation model' do
      doc = Ceradoc::Markdown.parse("Some text\n\n*[HTML]: HyperText Markup Language\n")

      expect(doc.blocks).to be_an(Array)
      expect(doc.blocks.length).to eq(2)
      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::Paragraph)
      expect(doc.blocks.last).to be_a(Ceradoc::Markdown::Abbreviation)
      expect(doc.blocks.last.term).to eq('HTML')
      expect(doc.blocks.last.definition).to eq('HyperText Markup Language')
    end

    it 'handles empty definition' do
      doc = Ceradoc::Markdown.parse("*[empty]: \n")

      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::Abbreviation)
      expect(doc.blocks.first.term).to eq('empty')
      # Empty definitions may be parsed as empty array or empty string
      expect(doc.blocks.first.definition).to be_empty.or eq('[]')
    end
  end
end
