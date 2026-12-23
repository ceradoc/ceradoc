# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Generic block objects from AsciiDoc and Markdown' do
  describe 'AsciiDoc block attribute lists (#587)' do
    let(:source) do
      "[[req-1]]\n[requirement,model=ogc,type=\"general\"]\n====\nA conforming file shall do the thing.\n====\n"
    end

    it 'preserves style and named attributes on the CoreModel block' do
      core = Ceradoc.parse(source, format: :asciidoc)
      block = core.children.first

      expect(block).to be_a(Ceradoc::CoreModel::ExampleBlock)
      expect(block.id).to eq('req-1')
      expect(block.block_semantic_type).to eq('requirement')
      expect(block.attr('model')).to eq('ogc')
      expect(block.attr('type')).to eq('general')
      expect(block.element_attributes.map { |a| [a.name, a.value] })
        .to contain_exactly(%w[model ogc], %w[type general])
    end

    it 'round-trips the block attribute list' do
      core = Ceradoc.parse(source, format: :asciidoc)
      text = Ceradoc.serialize(core, to: :asciidoc)

      expect(text).to include('[requirement,model=ogc,type=general]')
    end

    it 'does not treat structural styles as generic semantic types' do
      block = Ceradoc.parse("[source,ruby]\n----\nputs 1\n----\n", format: :asciidoc).children.first

      expect(block).to be_a(Ceradoc::CoreModel::SourceBlock)
      expect(block.language).to eq('ruby')
      expect(block.block_semantic_type).to be_nil
      expect(block.element_attributes).to be_nil
    end
  end

  describe 'Markdown attribute lists (#589)' do
    let(:md) { "{:.requirement #req-1 identifier=/req/pdf/header}\nThe statement.\n" }

    it 'keeps the model attribute list on the following block' do
      core = Ceradoc.parse(md, format: :markdown)
      block = core.children.first

      expect(block).to be_a(Ceradoc::CoreModel::ParagraphBlock)
      expect(block.id).to eq('req-1')
      expect(block.element_attributes.map { |a| [a.name, a.value] })
        .to contain_exactly(%w[id req-1], %w[identifier /req/pdf/header], %w[class requirement])
    end

    it 'recognizes the MN 110 attribute list without the kramdown colon' do
      core = Ceradoc.parse("{.requirement #req-1}\nThe statement.\n", format: :markdown)
      block = core.children.first

      expect(block.id).to eq('req-1')
      expect(block.element_attributes.map { |a| [a.name, a.value] }).to include(%w[class requirement])
    end

    it 'carries classes and named attributes in the semantic adapter' do
      core = Ceradoc::Markdown::MetanormaInput.transform(Ceradoc::Markdown.parse(md))
      block = core.children.first

      expect(block.id).to eq('req-1')
      expect(block.element_attributes.map { |a| [a.name, a.value] })
        .to contain_exactly(%w[identifier /req/pdf/header], %w[class requirement])
    end
  end

  describe 'Metanorma Markdown extension blocks (#588)' do
    let(:md) do
      "::: requirement{#req-1 identifier=/req/pdf/header}\nThe processor SHALL implement all CommonMark features.\n:::\n"
    end

    it 'parses ::: role{attrs} ... ::: as an ExtensionBlock model' do
      model = Ceradoc::Markdown.parse(md)
      block = model.blocks.first

      expect(block).to be_a(Ceradoc::Markdown::ExtensionBlock)
      expect(block.name).to eq('requirement')
      expect(block.id).to eq('req-1')
      expect(block.attributes.map { |a| [a.name, a.value] }).to eq([%w[identifier /req/pdf/header]])
    end

    it 'lowers the block to a generic CoreModel block carrying role and attributes' do
      core = Ceradoc.parse(md, format: :markdown)
      block = core.children.first

      expect(block).to be_a(Ceradoc::CoreModel::Block)
      expect(block.block_semantic_type).to eq('requirement')
      expect(block.id).to eq('req-1')
      expect(block.attr('identifier')).to eq('/req/pdf/header')
      expect(block.content).to include('The processor SHALL implement all CommonMark features.')
    end

    it 'round-trips the extension block through Markdown' do
      core = Ceradoc.parse(md, format: :markdown)
      text = Ceradoc.serialize(core, to: :markdown)

      expect(text).to include('::: requirement{#req-1 identifier="/req/pdf/header"}')
      reparsed = Ceradoc.parse(text, format: :markdown).children.first
      expect(reparsed.block_semantic_type).to eq('requirement')
      expect(reparsed.id).to eq('req-1')
    end
  end
end
