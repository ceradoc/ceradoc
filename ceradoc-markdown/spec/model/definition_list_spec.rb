# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Markdown::DefinitionList do
  describe '.new' do
    it 'creates a definition list with items' do
      term = Ceradoc::Markdown::DefinitionTerm.new(
        text: 'kramdown',
        definitions: [
          Ceradoc::Markdown::DefinitionItem.new(content: 'A Markdown parser')
        ]
      )
      list = described_class.new(items: [term])

      expect(list.items).to be_an(Array)
      expect(list.items.first).to be_a(Ceradoc::Markdown::DefinitionTerm)
      expect(list.items.first.text).to eq('kramdown')
    end
  end

  describe 'serialization' do
    it 'serializes to Markdown format' do
      term = Ceradoc::Markdown::DefinitionTerm.new(
        text: 'term',
        definitions: [
          Ceradoc::Markdown::DefinitionItem.new(content: 'definition')
        ]
      )
      list = described_class.new(items: [term])

      expect(Ceradoc::Markdown::Serializer.serialize(list)).to eq("term\n: definition")
    end
  end
end

RSpec.describe Ceradoc::Markdown::DefinitionTerm do
  describe '.new' do
    it 'creates a term with text' do
      term = described_class.new(text: 'API')

      expect(term.text).to eq('API')
      expect(term.definitions).to eq([])
    end

    it 'creates a term with definitions' do
      defn = Ceradoc::Markdown::DefinitionItem.new(content: 'Application Programming Interface')
      term = described_class.new(text: 'API', definitions: [defn])

      expect(term.definitions).to be_an(Array)
      expect(term.definitions.first.content).to eq('Application Programming Interface')
    end
  end
end

RSpec.describe Ceradoc::Markdown::DefinitionItem do
  describe '.new' do
    it 'creates a definition with content' do
      defn = described_class.new(content: 'A definition')

      expect(defn.content).to eq('A definition')
    end
  end
end

RSpec.describe 'Definition List Parsing' do
  describe 'definition list model transformation' do
    it 'transforms AST to DefinitionList model' do
      doc = Ceradoc::Markdown.parse("kram\n: down\n")

      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::DefinitionList)
      list = doc.blocks.first
      expect(list.items).to be_an(Array)
      expect(list.items.first.text).to eq('kram')
      expect(list.items.first.definitions.first.content).to eq('down')
    end

    it 'handles multiple terms and definitions' do
      doc = Ceradoc::Markdown.parse("term1\n: def1\n\nterm2\n: def2\n")

      expect(doc.blocks.first).to be_a(Ceradoc::Markdown::DefinitionList)
      list = doc.blocks.first
      expect(list.items.length).to eq(2)
      expect(list.items[0].text).to eq('term1')
      expect(list.items[1].text).to eq('term2')
    end
  end
end
