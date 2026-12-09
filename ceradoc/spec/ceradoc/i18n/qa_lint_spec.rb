# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::I18n::QaLint do
  def link(target, text)
    Ceradoc::CoreModel::LinkElement.new(target: target, content: text)
  end

  def paragraph_with(children)
    Ceradoc::CoreModel::ParagraphBlock.new(content: 'body', children: children)
  end

  describe '.check_unit' do
    it 'passes a faithful translation' do
      diagnostics = described_class.check_unit(
        source_text: 'See section 3.2 for details.',
        translated_text: '詳細は3.2を参照。'
      )

      expect(diagnostics).to eq([])
    end

    it 'flags a lost number as I18N010' do
      diagnostics = described_class.check_unit(
        source_text: 'See section 3.2 for details.',
        translated_text: '詳細はこの節を参照。'
      )

      expect(diagnostics.map(&:code)).to eq(['I18N010'])
      expect(diagnostics.first.message).to include('3.2')
    end

    it 'flags a lost cross-reference target as I18N010' do
      diagnostics = described_class.check_unit(
        source_text: 'same',
        translated_text: 'same',
        source_children: [link('scope-section', 'Scope')],
        translated_children: []
      )

      expect(diagnostics.map(&:code)).to eq(['I18N010'])
      expect(diagnostics.first.message).to include('scope-section')
    end

    it 'flags changed inline tag order as I18N011' do
      bold = Ceradoc::CoreModel::InlineElement.new(format_type: 'bold')
      italic = Ceradoc::CoreModel::InlineElement.new(format_type: 'italic')

      diagnostics = described_class.check_unit(
        source_text: 'x', translated_text: 'x',
        source_children: [bold, italic],
        translated_children: [italic, bold]
      )

      expect(diagnostics.map(&:code)).to eq(['I18N011'])
    end

    it 'passes matching inline skeletons' do
      bold = Ceradoc::CoreModel::InlineElement.new(format_type: 'bold')

      diagnostics = described_class.check_unit(
        source_text: 'x', translated_text: 'x',
        source_children: [bold], translated_children: [bold]
      )

      expect(diagnostics).to eq([])
    end
  end
end
