# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Rst::Parser do
  subject(:parser) { described_class.new }

  def block_of(document, klass)
    Array(document.blocks).find { |block| block.is_a?(klass) }
  end

  describe 'the sealed grammar artifact' do
    it 'exists next to the grammar source' do
      expect(File).to exist(described_class::ARTIFACT_PATH)
      expect(File).to exist(described_class::SOURCE_PATH)
    end

    it 'is fresh against the grammar source' do
      artifact = Parsanol::PARG::Artifact.load(described_class::ARTIFACT_PATH)
      expect(artifact.fresh_against?(File.read(described_class::SOURCE_PATH))).to be(true)
    end

    it 'compiles to the same semantics as the committed artifact' do
      skip 'native extension unavailable' unless Ceradoc::Native.available?

      compiled = JSON.parse(
        Ceradoc::Native.compile_artifact(File.read(described_class::SOURCE_PATH), nil)
      )
      committed = JSON.parse(File.read(described_class::ARTIFACT_PATH))
      expect(compiled['semantics_hash']).to eq(committed['semantics_hash'])
      expect(compiled['source_hash']).to eq(committed['source_hash'])
    end
  end

  describe '#parse' do
    it 'produces the typed document model' do
      document = parser.parse("Hello.\n")
      expect(document).to be_a(Ceradoc::Rst::Model::Document)
      expect(document.blocks).to all(be_a(Ceradoc::Rst::Model::Base))
    end

    it 'promotes a lone leading section to the document title' do
      document = parser.parse("Title\n=====\n\nBody.\n")
      expect(document.title).to be_a(Ceradoc::Rst::Model::Title)
      expect(document.title.text).to eq('Title')
      expect(document.title.adornment).to eq('=')
      expect(document.blocks.map(&:class)).to eq([Ceradoc::Rst::Model::Paragraph])
    end

    it 'keeps sibling sections at the same level as sections' do
      document = parser.parse("A\n=\n\nB\n=\n")
      expect(document.title).to be_nil
      expect(document.blocks.map(&:class)).to all(eq(Ceradoc::Rst::Model::Section))
    end

    it 'assigns section levels by order of first adornment use' do
      document = parser.parse("A\n=\n\nB\n-\n\nC\n~\n\nD\n-\n\nE\n=\n")
      levels = document.blocks.map(&:level)
      expect(levels).to eq([1, 2, 3, 2, 1])
    end

    it 'parses empty input to an empty document' do
      document = parser.parse('')
      expect(document).to be_a(Ceradoc::Rst::Model::Document)
      expect(document.title).to be_nil
      expect(document.blocks).to eq([])
    end

    it 'parses blank lines only to an empty document' do
      document = parser.parse("\n\n\n")
      expect(document.title).to be_nil
      expect(document.blocks).to eq([])
    end

    it 'supports an overline section' do
      document = parser.parse("=====\nTitle\n=====\n\n=====\nOther\n=====\n")
      section = document.blocks.first
      expect(section.overline).to be(true)
      expect(section.title).to eq('Title')
    end

    it 'parses a transition' do
      transition = block_of(parser.parse("A.\n\n----\n\nB.\n"), Ceradoc::Rst::Model::Transition)
      expect(transition.adornment).to eq('-')
    end

    it 'parses a paragraph and its inline children' do
      paragraph = block_of(parser.parse("Hello *world*.\n"), Ceradoc::Rst::Model::Paragraph)
      expect(paragraph.text).to eq('Hello *world*.')
      expect(paragraph.children.map(&:class))
        .to eq([Ceradoc::Rst::Model::Text, Ceradoc::Rst::Model::Emphasis,
                Ceradoc::Rst::Model::Text])
    end

    it 'parses a bullet list with markers and nested item blocks' do
      list = block_of(parser.parse("* one\n* two\n\n  nested\n"), Ceradoc::Rst::Model::BulletList)
      expect(list.items.map(&:marker)).to eq(%w[* *])
      expect(list.items.map(&:text)).to eq(%w[one two])
      expect(list.items.last.blocks.map(&:class)).to eq([Ceradoc::Rst::Model::Paragraph])
    end

    it 'parses an enumerated list and records its enumerator' do
      list = block_of(parser.parse("1. one\n2. two\n"), Ceradoc::Rst::Model::EnumeratedList)
      expect(list.enumerator).to eq('1.')
      expect(list.items.map(&:marker)).to eq(%w[1. 2.])
    end

    it 'parses an alphabetic enumerator' do
      list = block_of(parser.parse("a. one\nb. two\n"), Ceradoc::Rst::Model::EnumeratedList)
      expect(list.enumerator).to eq('a.')
    end

    it 'starts a new enumerated list when the enumerator family changes' do
      document = parser.parse("#. auto\n\n1. first\n2. second\n")
      lists = document.blocks.grep(Ceradoc::Rst::Model::EnumeratedList)
      expect(lists.map(&:enumerator)).to eq(['#.', '1.'])
      expect(lists.map { |list| list.items.map(&:text) }).to eq([['auto'], %w[first second]])
    end

    it 'starts a new enumerated list when the marker suffix changes' do
      document = parser.parse("1. first\n\n1) second\n")
      lists = document.blocks.grep(Ceradoc::Rst::Model::EnumeratedList)
      expect(lists.map(&:enumerator)).to eq(['1.', '1)'])
    end

    it 'parses a definition list with term and definition' do
      list = block_of(parser.parse("term\n   body\n"), Ceradoc::Rst::Model::DefinitionList)
      term = list.items.first
      expect(term).to be_a(Ceradoc::Rst::Model::DefinitionTerm)
      expect(term.text).to eq('term')
      expect(term.definitions.first.blocks.map(&:class)).to eq([Ceradoc::Rst::Model::Paragraph])
    end

    it 'parses a field list' do
      list = block_of(parser.parse(":Author: Alice\n:Version: 2\n"), Ceradoc::Rst::Model::FieldList)
      expect(list.fields.map(&:name)).to eq(%w[Author Version])
      expect(list.fields.map(&:value)).to eq(%w[Alice 2])
    end

    it 'parses a block quote' do
      quote = block_of(parser.parse("   quoted\n"), Ceradoc::Rst::Model::BlockQuote)
      expect(quote.blocks.map(&:class)).to eq([Ceradoc::Rst::Model::Paragraph])
    end

    it 'parses a line block' do
      block = block_of(parser.parse("| one\n| two\n"), Ceradoc::Rst::Model::LineBlock)
      expect(block.lines.map(&:text)).to eq(%w[one two])
    end

    it 'parses a literal block' do
      block = block_of(parser.parse("Text::\n\n   literal\n"), Ceradoc::Rst::Model::LiteralBlock)
      expect(block.content).to eq('literal')
    end

    it 'parses a code directive with its language' do
      block = block_of(parser.parse(".. code:: python\n\n   print(1)\n"),
                       Ceradoc::Rst::Model::LiteralBlock)
      expect(block.language).to eq('python')
      expect(block.content).to eq('print(1)')
    end

    it 'parses a doctest block' do
      block = block_of(parser.parse(">>> print(1)\n1\n"), Ceradoc::Rst::Model::DoctestBlock)
      expect(block.content).to eq(">>> print(1)\n1")
    end

    it 'parses a directive with argument, options and content' do
      directive = block_of(parser.parse(".. note:: Watch out\n   :class: warning\n\n   Body.\n"),
                           Ceradoc::Rst::Model::Directive)
      expect(directive.name).to eq('note')
      expect(directive.argument).to eq('Watch out')
      expect(directive.options.map(&:name)).to eq(['class'])
      expect(directive.options.map(&:value)).to eq(['warning'])
      expect(directive.blocks.map(&:class)).to eq([Ceradoc::Rst::Model::Paragraph])
    end

    it 'parses footnote, citation, substitution and target definitions' do
      document = parser.parse(<<~RST)
        .. [1] A footnote.
        .. [CIT2001] A citation.
        .. |sub| replace:: text
        .. _name: https://example.com
      RST
      expect(block_of(document, Ceradoc::Rst::Model::Footnote).label).to eq('1')
      expect(block_of(document, Ceradoc::Rst::Model::Citation).label).to eq('CIT2001')
      substitution = block_of(document, Ceradoc::Rst::Model::SubstitutionDefinition)
      expect(substitution.name).to eq('sub')
      expect(substitution.directive).to eq('replace')
      target = block_of(document, Ceradoc::Rst::Model::Target)
      expect(target.name).to eq('name')
      expect(target.uri).to eq('https://example.com')
    end

    it 'parses a comment' do
      comment = block_of(parser.parse(".. a comment\n"), Ceradoc::Rst::Model::Comment)
      expect(comment.text).to eq('a comment')
    end

    it 'parses a grid table with a header row' do
      table = block_of(parser.parse(<<~RST), Ceradoc::Rst::Model::GridTable)
        +------+------+
        | h1   | h2   |
        +======+======+
        | a    | b    |
        +------+------+
      RST
      expect(table.header_rows).to eq(1)
      expect(table.rows.map { |row| row.cells.map(&:text) }).to eq([%w[h1 h2], %w[a b]])
    end

    it 'parses a simple table' do
      table = block_of(parser.parse(<<~RST), Ceradoc::Rst::Model::SimpleTable)
        ====  ====
        c1    c2
        ====  ====
        d1    d2
        ====  ====
      RST
      expect(table.header_rows).to eq(1)
      expect(table.rows.map { |row| row.cells.map(&:text) }).to eq([%w[c1 c2], %w[d1 d2]])
    end

    it 'parses the reference fixture' do
      document = parser.parse(File.read(File.expand_path('../../fixtures/rst/document.rst', __dir__)))
      expect(document.title.text).to eq('Title')
      classes = document.blocks.map(&:class)
      expect(classes).to include(Ceradoc::Rst::Model::Section)
      expect(classes).to include(Ceradoc::Rst::Model::FieldList)
      expect(classes).to include(Ceradoc::Rst::Model::GridTable)
      expect(classes).to include(Ceradoc::Rst::Model::SimpleTable)
      expect(classes).to include(Ceradoc::Rst::Model::Directive)
      expect(classes).to include(Ceradoc::Rst::Model::Transition)
    end
  end

  describe '#parse_inline' do
    def inline_classes(text)
      parser.parse_inline(text).map(&:class)
    end

    it 'parses plain text' do
      expect(parser.parse_inline('plain')).to eq([Ceradoc::Rst::Model::Text.new(text: 'plain')])
    end

    it 'parses emphasis, strong and inline literal' do
      expect(inline_classes('*a* and **b** and ``c``'))
        .to eq([Ceradoc::Rst::Model::Emphasis, Ceradoc::Rst::Model::Text,
                Ceradoc::Rst::Model::Strong, Ceradoc::Rst::Model::Text,
                Ceradoc::Rst::Model::Literal])
    end

    it 'parses interpreted text with and without a role' do
      nodes = parser.parse_inline(':ref:`label` and `plain`')
      expect(nodes.first).to be_a(Ceradoc::Rst::Model::InterpretedText)
      expect(nodes.first.role).to eq('ref')
      expect(nodes.first.text).to eq('label')
      expect(nodes.last).to be_a(Ceradoc::Rst::Model::InterpretedText)
      expect(nodes.last.role).to be_nil
    end

    it 'parses an embedded-URI reference, a phrase reference and an anonymous one' do
      embedded = parser.parse_inline('`Python <https://python.org>`_').first
      expect(embedded).to be_a(Ceradoc::Rst::Model::Reference)
      expect(embedded.target).to eq('https://python.org')

      phrase = parser.parse_inline('`text`_').first
      expect(phrase.target).to be_nil
      expect(phrase.anonymous).to be(false)

      anonymous = parser.parse_inline('`text`__').first
      expect(anonymous.anonymous).to be(true)
    end

    it 'parses footnote, citation and substitution references' do
      expect(parser.parse_inline('[1]_').first).to be_a(Ceradoc::Rst::Model::FootnoteReference)
      expect(parser.parse_inline('[CIT]_').first).to be_a(Ceradoc::Rst::Model::CitationReference)
      expect(parser.parse_inline('|sub|').first).to be_a(Ceradoc::Rst::Model::SubstitutionReference)
    end

    it 'parses an inline internal target' do
      node = parser.parse_inline('_`name`').first
      expect(node).to be_a(Ceradoc::Rst::Model::InlineTarget)
      expect(node.name).to eq('name')
    end

    it 'folds a backslash escape into literal text' do
      expect(parser.parse_inline('\*')).to eq([Ceradoc::Rst::Model::Text.new(text: '*')])
    end

    it 'merges adjacent text runs' do
      expect(parser.parse_inline('a:b')).to eq([Ceradoc::Rst::Model::Text.new(text: 'a:b')])
    end

    it 'keeps unterminated markup as text rather than dropping it' do
      expect(parser.parse_inline('unclosed *emphasis'))
        .to eq([Ceradoc::Rst::Model::Text.new(text: 'unclosed *emphasis')])
    end
  end
end
