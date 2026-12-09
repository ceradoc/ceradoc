# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::CoreModel::LanguageSelector do
  def section(title, lang: nil, children: [])
    Ceradoc::CoreModel::SectionElement.new(
      title: title,
      level: 2,
      lang: lang,
      children: children
    )
  end

  def paragraph(text)
    Ceradoc::CoreModel::ParagraphBlock.new(content: text)
  end

  def document(children)
    Ceradoc::CoreModel::DocumentElement.new(children: children)
  end

  let(:tree) do
    document([
               section('Intro', children: [paragraph('base text')]),
               section('Ja', lang: 'ja', children: [
                         paragraph('japanese'),
                         section('Ja nested', lang: 'ja', children: [paragraph('nested ja')])
                       ]),
               section('En', lang: 'en', children: [paragraph('english')])
             ])
  end

  describe '.select' do
    it 'keeps only the matching language subtrees' do
      ja = described_class.select(tree, 'ja')

      expect(ja.children.map(&:title)).to eq(['Ja'])
    end

    it 'inherits the nearest tagged ancestor language' do
      ja = described_class.select(tree, 'ja')
      nested = ja.children.first.children.last

      expect(nested.title).to eq('Ja nested')
      expect(nested.lang).to eq('ja')
    end

    it 'selects the base tree for nil' do
      base = described_class.select(tree, nil)

      expect(base.children.map(&:title)).to eq(['Intro'])
    end

    it 'returns the full tree when everything matches' do
      uniform = document([section('A', lang: 'ja'), section('B', lang: 'ja')])
      result = described_class.select(uniform, 'ja')

      expect(result.children.map(&:title)).to eq(%w[A B])
    end

    it 'deep-copies: the source tree is untouched' do
      described_class.select(tree, 'ja')

      expect(tree.children.map(&:title)).to eq(%w[Intro Ja En])
    end

    it 'keeps non-section children of the root' do
      doc = document([paragraph('lead'), section('Ja', lang: 'ja')])
      result = described_class.select(doc, 'ja')

      expect(result.children.map { |c| c.class.name.split('::').last })
        .to eq(%w[ParagraphBlock SectionElement])
    end

    it 'raises on a non-structural tree' do
      expect { described_class.select(paragraph('x'), 'ja') }
        .to raise_error(ArgumentError, /expected a StructuralElement/)
    end
  end
end
