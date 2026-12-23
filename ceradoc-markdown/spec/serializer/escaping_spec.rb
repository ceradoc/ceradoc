# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Markdown::Serializer::Escaping do
  describe '.escape_stars' do
    it 'escapes unescaped stars' do
      expect(described_class.escape_stars('a*b*c')).to eq('a\\*b\\*c')
    end

    it 'leaves already escaped stars untouched' do
      expect(described_class.escape_stars('a\\*b')).to eq('a\\*b')
    end
  end

  describe '.code_span' do
    it 'wraps plain text in single backticks' do
      expect(described_class.code_span('a')).to eq('`a`')
    end

    it 'pads and uses a longer fence for text containing backticks' do
      expect(described_class.code_span('`')).to eq('`` ` ``')
      expect(described_class.code_span('``some``')).to eq('``` ``some`` ```')
      expect(described_class.code_span(' literal backtick')).to eq('` literal backtick`')
      expect(described_class.code_span(' a ')).to eq('`  a  `')
    end
  end

  describe '.escape_boundary_stars' do
    it 'escapes leading and trailing star runs at emphasis boundaries' do
      expect(
        described_class.escape_boundary_stars('*x*', escape_leading: true, escape_trailing: true)
      ).to eq('\\*x\\*')
      expect(
        described_class.escape_boundary_stars('**ed', escape_leading: true, escape_trailing: false)
      ).to eq('\\*\\*ed')
    end

    it 'leaves stars untouched without an emphasis boundary' do
      expect(
        described_class.escape_boundary_stars('*x*', escape_leading: false, escape_trailing: false)
      ).to eq('*x*')
    end
  end
end

RSpec.describe 'Markdown serializer round-trip escaping' do
  def serialize(element)
    Ceradoc::Markdown::Serializer.serialize(element)
  end

  it 'escapes stars inside emphasis and strong text' do
    emphasis = Ceradoc::Markdown::Emphasis.new(text: 'nest**ed')
    strong = Ceradoc::Markdown::Strong.new(text: 'hard*ly')

    expect(serialize(emphasis)).to eq('*nest\\*\\*ed*')
    expect(serialize(strong)).to eq('**hard\\*ly**')
  end

  it 'escapes boundary stars in text adjacent to emphasis' do
    para = Ceradoc::Markdown::Paragraph.new(
      children: [
        Ceradoc::Markdown::Emphasis.new(text: 'end'),
        Ceradoc::Markdown::Text.new(content: '*tail')
      ]
    )

    expect(serialize(para)).to eq('*end*\\*tail')
  end

  it 'separates consecutive definition lists with an EOB marker' do
    list = Ceradoc::Markdown::DefinitionList.new(
      items: [
        Ceradoc::Markdown::DefinitionTerm.new(
          text: 'term',
          definitions: [Ceradoc::Markdown::DefinitionItem.new(content: 'def')]
        )
      ]
    )
    doc = Ceradoc::Markdown::Document.new(blocks: [list, list])

    expect(serialize(doc)).to include("\n\n^\n\n")
  end

  it 'does not prefix a lazy setext underline in a blockquote' do
    quote = Ceradoc::Markdown::Blockquote.new(content: "Not a Header\n-\n")

    expect(serialize(quote)).to eq("> Not a Header\n-\n")
  end

  it 'autolinks only when the URL equals the text and has no underscore' do
    plain = Ceradoc::Markdown::Link.new(url: 'http://x.test/a', text: 'http://x.test/a')
    underscored = Ceradoc::Markdown::Link.new(
      url: 'http://x.test/a_b', text: 'http://x.test/a_b'
    )

    expect(serialize(plain)).to eq('<http://x.test/a>')
    expect(serialize(underscored)).to eq('[http://x.test/a_b](http://x.test/a_b)')
  end
end
