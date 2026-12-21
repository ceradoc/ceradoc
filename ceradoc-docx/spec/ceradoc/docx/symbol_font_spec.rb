# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Docx::Transform::SymbolFont do
  describe '.map_text' do
    it 'maps Wingdings PUA glyphs to Unicode equivalents' do
      expect(described_class.map_text('', 'Wingdings')).to eq('⚫◼')
    end

    it 'maps ZapfDingbats PUA glyphs to Unicode equivalents' do
      expect(described_class.map_text('', 'ZapfDingbats')).to eq('●■')
    end

    it 'leaves text unchanged for non-symbol fonts' do
      expect(described_class.map_text('plain text', 'Arial')).to eq('plain text')
    end
  end

  describe '.map_char_code' do
    it 'maps a w:sym hex code through the symbol font table' do
      expect(described_class.map_char_code('F06C', 'Wingdings')).to eq('⚫')
    end

    it 'reports an unmapped PUA glyph' do
      expect do
        described_class.map_char_code('F0FF', 'Wingdings')
      end.to output(/Unmapped symbol-font glyph U\+F0FF in font Wingdings/).to_stderr
    end
  end
end

RSpec.describe Ceradoc::Docx::Transform::Rules::RunRule do
  subject(:rule) { described_class.new }

  let(:context) { Ceradoc::Docx::Transform::Context.new }

  it 'maps PUA text in a run whose font is a symbol font' do
    run = build_run('')
    run.properties = Uniword::Wordprocessingml::RunProperties.new(
      fonts: Uniword::Properties::RunFonts.new(ascii: 'Wingdings')
    )

    expect(rule.apply(run, context)).to eq('⚫◼')
  end

  it 'maps PUA text through a run character style font' do
    style = Uniword::Wordprocessingml::Style.new(
      styleId: 'SymChar',
      type: 'character',
      rPr: Uniword::Wordprocessingml::RunProperties.new(
        fonts: Uniword::Properties::RunFonts.new(ascii: 'Wingdings')
      )
    )
    styles = Uniword::Wordprocessingml::StylesConfiguration.new(include_defaults: false)
    styles.add_style(style)
    styled_context = Ceradoc::Docx::Transform::Context.new(styles_configuration: styles)

    run = build_run('')
    run.properties = Uniword::Wordprocessingml::RunProperties.new(
      style: Uniword::Properties::RunStyleReference.new(value: 'SymChar')
    )

    expect(rule.apply(run, styled_context)).to eq('⚫')
  end

  it 'maps a w:sym element through its symbol font' do
    run = Uniword::Wordprocessingml::Run.new
    run.sym = Uniword::Wordprocessingml::Symbol.new(font: 'Wingdings', char: 'F06C')

    expect(rule.apply(run, context)).to eq('⚫')
  end
end
