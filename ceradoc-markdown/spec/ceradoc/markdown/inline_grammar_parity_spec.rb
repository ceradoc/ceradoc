# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/markdown'

RSpec.describe 'ceradoc-markdown.parg inline artifact parity with the Ruby DSL' do
  def normalize(obj)
    case obj
    when Parsanol::Slice then obj.to_s
    when Hash then obj.transform_values { |v| normalize(v) }
    when Array then obj.map { |v| normalize(v) }
    else obj
    end
  end

  inline_corpus = [
    '**bold** and _em_ text',
    '`code` and ``double`` and ` x `',
    'a &amp; b &#65; &#x42; &#x1F600; &unknown;',
    '\\* not em \\_ and \\`code\\`',
    'left*flank*right and a**b**c',
    '*not em* because space * x',
    '***both*** and **_mix_**',
    "before \0 after",
    'he*llo* x',
    '(*a*) and _b_c_',
    '[x](http://y) and ![alt](img.png)',
    '``co`de``'
  ]

  inline_corpus.each do |input|
    it "parses inline #{input.inspect} identically" do
      dsl = Ceradoc::Markdown::SpecSupport::InlineParser.new.parse(input, mode: :ruby)
      parg = Ceradoc::Markdown::Parser::Grammar.parse_inline(input)

      expect(normalize(parg)).to eq(normalize(dsl))
    end
  end

  [
    '[label](http://x)',
    '![alt](img.png)',
    '*em* [label](dest)'
  ].each do |input|
    it "parses metanorma inline #{input.inspect} identically" do
      dsl = Ceradoc::Markdown::SpecSupport::MetanormaInlineParser.new.parse(input, mode: :ruby)
      parg = Ceradoc::Markdown::Parser::Grammar.parse_metanorma_inline(input)

      expect(normalize(parg)).to eq(normalize(dsl))
    end
  end
end
