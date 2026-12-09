# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::I18n::Transplant do
  def paragraph(text)
    Ceradoc::CoreModel::ParagraphBlock.new(content: text)
  end

  def section(id, title, *children)
    Ceradoc::CoreModel::SectionElement.new(id: id, title: title, level: 2, children: children)
  end

  let(:base) do
    Ceradoc::CoreModel::DocumentElement.new(children: [
                                              section('intro', 'Introduction', paragraph('See section 3.2.')),
                                              section('scope', 'Scope', paragraph('Plain body.'))
                                            ])
  end

  describe '.build_map' do
    it 'pairs sections anchor-first with digests and provenance' do
      translated = Ceradoc::CoreModel::DocumentElement.new(children: [
                                                             section('intro', 'Introduction', paragraph('3.2を参照。')),
                                                             section('scope', 'Scope', paragraph('本文。'))
                                                           ])

      map = described_class.build_map(base, translated, source_lang: 'en', target_lang: 'ja')

      expect(map).to be_a(Ceradoc::I18n::AlignmentMap)
      expect(map.source_lang).to eq('en')
      expect(map.units.map(&:key)).to eq(%w[intro scope])
      expect(map.units.first.status).to eq('mt')
      expect(map.units.first.provenance.engine).to eq('noop')
      expect(map.units.first.source_digest).to eq(map.units.first.provenance.source_digest)
      expect(map.units.first.translated_digest).not_to eq(map.units.first.source_digest)
    end

    it 'raises on unaligned trees' do
      short = Ceradoc::CoreModel::DocumentElement.new(children: [section('intro', 'Introduction')])

      expect { described_class.build_map(base, short, source_lang: 'en', target_lang: 'ja') }
        .to raise_error(ArgumentError, /not structurally aligned/)
    end
  end

  describe '.transplant' do
    it 'round-trips to the original tree under identity translation' do
      result = described_class.transplant(base, base)

      expect(result.children.map(&:title)).to eq(base.children.map(&:title))
      expect(result.children.map { |s| s.children.map(&:content) })
        .to eq(base.children.map { |s| s.children.map(&:content) })
    end

    it 'moves translated paragraph text without rebuilding structure' do
      translated = Ceradoc::CoreModel::DocumentElement.new(children: [
                                                             section('intro', 'Introduction', paragraph('3.2を参照。')),
                                                             section('scope', 'Scope', paragraph('本文。'))
                                                           ])

      result = described_class.transplant(base, translated)

      # structure is the BASE tree's: same ids and titles, new texts
      expect(result.children.map(&:id)).to eq(%w[intro scope])
      expect(result.children.first.children.first.content).to eq('3.2を参照。')
      expect(result.children.first.title).to eq('Introduction')
    end

    it 'does not mutate the base tree' do
      translated = Ceradoc::CoreModel::DocumentElement.new(children: [
                                                             section('intro', 'Introduction', paragraph('変更')),
                                                             section('scope', 'Scope', paragraph('Plain body.'))
                                                           ])

      described_class.transplant(base, translated)

      expect(base.children.first.children.first.content).to eq('See section 3.2.')
    end
  end
end
