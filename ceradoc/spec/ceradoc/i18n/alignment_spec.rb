# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

RSpec.describe Ceradoc::I18n::Alignment do
  def section(title, level: 2, lang: nil, children: [])
    Ceradoc::CoreModel::SectionElement.new(
      title: title, level: level, lang: lang, children: children
    )
  end

  def document(children)
    Ceradoc::CoreModel::DocumentElement.new(children: children)
  end

  describe '.check_paths' do
    it 'accepts declared language siblings' do
      Dir.mktmpdir do |dir|
        %w[en ja].each { |lang| FileUtils.mkdir_p(File.join(dir, lang)) }

        expect(described_class.check_paths(dir, languages: %w[en ja])).to eq([])
      end
    end

    it 'diagnoses a missing declared language directory' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, 'en'))

        diagnostics = described_class.check_paths(dir, languages: %w[en ja])

        expect(diagnostics.map(&:code)).to eq(['I18N003'])
        expect(diagnostics.first.anchor).to end_with('/ja')
        expect(diagnostics.first.message).to include('missing')
      end
    end

    it 'diagnoses an undeclared directory among the language siblings' do
      Dir.mktmpdir do |dir|
        %w[en ja images].each { |name| FileUtils.mkdir_p(File.join(dir, name)) }

        diagnostics = described_class.check_paths(dir, languages: %w[en ja])

        expect(diagnostics.map(&:anchor)).to include(a_string_ending_with('/images'))
        expect(diagnostics.map(&:message).join).to include('not a declared language')
      end
    end

    it 'accepts undeclared roots when no languages are declared' do
      Dir.mktmpdir do |dir|
        %w[en assets].each { |name| FileUtils.mkdir_p(File.join(dir, name)) }

        expect(described_class.check_paths(dir)).to eq([])
      end
    end
  end

  describe '.structure_diff' do
    it 'passes for structurally aligned trees' do
      base = document([section('Overview'), section('Scope')])
      other = document([section('Overview', lang: 'ja'), section('Scope', lang: 'ja')])

      expect(described_class.structure_diff(base, other)).to eq([])
    end

    it 'reports a section count mismatch' do
      base = document([section('Overview'), section('Scope')])
      other = document([section('Overview')])

      entries = described_class.structure_diff(base, other)

      expect(entries.size).to eq(1)
      expect(entries.first[:reason]).to include('section count differs')
    end

    it 'reports a level mismatch at the offending section' do
      base = document([section('Overview'), section('Scope', level: 2)])
      other = document([section('Overview'), section('Scope', level: 3)])

      entries = described_class.structure_diff(base, other)

      expect(entries.first[:path].last).to eq('Scope')
      expect(entries.first[:reason]).to include('level differs')
    end

    it 'reports a title mismatch' do
      base = document([section('Overview')])
      other = document([section('Introduction')])

      entries = described_class.structure_diff(base, other)

      expect(entries.first[:reason]).to include('title differs')
    end

    it 'compares nested sections recursively' do
      base = document([section('Parent', children: [section('Child A'), section('Child B')])])
      other = document([section('Parent', children: [section('Child A')])])

      entries = described_class.structure_diff(base, other)

      expect(entries.first[:path]).to include('Parent')
      expect(entries.first[:reason]).to include('section count differs')
    end
  end

  describe '.lint' do
    it 'emits I18N003 diagnostics on the shared currency' do
      base = document([section('Overview'), section('Scope')])
      other = document([section('Overview')])

      diagnostics = described_class.lint(base, other, anchor_base: 'en/guide.adoc',
                                                      anchor_other: 'ja/guide.adoc')

      expect(diagnostics.size).to eq(1)
      diagnostic = diagnostics.first
      expect(diagnostic).to be_a(Ceradoc::Lint::Diagnostic)
      expect(diagnostic.code).to eq('I18N003')
      expect(diagnostic.severity).to eq('error')
      expect(diagnostic.anchor).to eq('en/guide.adoc')
      expect(diagnostic.message).to include('structural misalignment')
    end

    it 'returns no diagnostics for aligned trees' do
      base = document([section('Overview')])
      other = document([section('Overview', lang: 'ja')])

      expect(described_class.lint(base, other, anchor_base: 'en', anchor_other: 'ja')).to eq([])
    end
  end
end
