# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Rst::Serializer do
  def rst(model)
    described_class.serialize(model)
  end

  def block(*models)
    Ceradoc::Rst::Model::Document.new(blocks: models)
  end

  describe '.serialize' do
    it 'refuses a CoreModel node instead of silently transforming it' do
      core = Ceradoc::CoreModel::DocumentElement.new
      expect { rst(core) }.to raise_error(ArgumentError, /route CoreModel through/)
    end

    it 'refuses a non-model argument' do
      expect { rst('text') }.to raise_error(ArgumentError, /takes a Ceradoc::Rst::Model node/)
    end

    it 'raises for a model with no registered serializer' do
      expect { rst(block(Ceradoc::Rst::Model::TableRow.new)) }
        .to raise_error(ArgumentError, /no RST serializer for/)
    end
  end

  describe 'document structure' do
    it 'emits the promoted title and the blocks' do
      document = Ceradoc::Rst.parse("Title\n=====\n\nBody.\n")
      expect(rst(document)).to eq("Title\n=====\n\nBody.\n")
    end

    it 'emits a section with the adornment of its level' do
      document = Ceradoc::Rst.parse("A\n=\n\nB\n-\n")
      expect(rst(document)).to eq("A\n=\n\nB\n-\n")
    end

    it 'emits an overline section' do
      document = Ceradoc::Rst.parse("=====\nA\n=====\n\n=====\nB\n=====\n")
      expect(rst(document)).to eq("=\nA\n=\n\n=\nB\n=\n")
    end

    it 'emits a transition' do
      expect(rst(block(Ceradoc::Rst::Model::Transition.new(adornment: '~')))).to eq("~~~~\n")
    end
  end

  describe 'lists and definitions' do
    it 'emits a bullet list with its markers and nested blocks' do
      list = Ceradoc::Rst::Model::BulletList.new(
        items: [
          Ceradoc::Rst::Model::ListItem.new(
            marker: '*', text: 'one',
            children: [Ceradoc::Rst::Model::Text.new(text: 'one')]
          ),
          Ceradoc::Rst::Model::ListItem.new(
            marker: '*', text: 'two',
            children: [Ceradoc::Rst::Model::Text.new(text: 'two')],
            blocks: [Ceradoc::Rst::Model::Paragraph.new(
              text: 'nested', children: [Ceradoc::Rst::Model::Text.new(text: 'nested')]
            )]
          )
        ]
      )
      expect(rst(block(list))).to eq("* one\n* two\n\n   nested\n")
    end

    it 'renumbers an enumerated list from its recorded enumerator' do
      list = Ceradoc::Rst::Model::EnumeratedList.new(
        enumerator: 'a.',
        items: %w[one two].map do |text|
          Ceradoc::Rst::Model::ListItem.new(
            marker: 'a.', text: text, children: [Ceradoc::Rst::Model::Text.new(text: text)]
          )
        end
      )
      expect(rst(block(list))).to eq("a. one\nb. two\n")
    end

    it 'keeps the auto enumerator' do
      list = Ceradoc::Rst::Model::EnumeratedList.new(
        enumerator: '#.',
        items: %w[one two].map do |text|
          Ceradoc::Rst::Model::ListItem.new(
            marker: '#.', text: text, children: [Ceradoc::Rst::Model::Text.new(text: text)]
          )
        end
      )
      expect(rst(block(list))).to eq("#. one\n#. two\n")
    end

    it 'emits a definition list' do
      list = Ceradoc::Rst::Model::DefinitionList.new(
        items: [
          Ceradoc::Rst::Model::DefinitionTerm.new(
            text: 'term', children: [Ceradoc::Rst::Model::Text.new(text: 'term')],
            definitions: [
              Ceradoc::Rst::Model::Definition.new(
                blocks: [Ceradoc::Rst::Model::Paragraph.new(
                  text: 'body', children: [Ceradoc::Rst::Model::Text.new(text: 'body')]
                )]
              )
            ]
          )
        ]
      )
      expect(rst(block(list))).to eq("term\n   body\n")
    end

    it 'emits a field list' do
      list = Ceradoc::Rst::Model::FieldList.new(
        fields: [
          Ceradoc::Rst::Model::Field.new(
            name: 'Author', value: 'Alice',
            children: [Ceradoc::Rst::Model::Text.new(text: 'Alice')]
          )
        ]
      )
      expect(rst(block(list))).to eq(":Author: Alice\n")
    end
  end

  describe 'verbatim and explicit markup' do
    it 'emits a literal block behind a bare :: marker' do
      literal = Ceradoc::Rst::Model::LiteralBlock.new(content: "a\nb")
      expect(rst(block(literal))).to eq("::\n\n   a\n   b\n")
    end

    it 'emits a code directive with its language' do
      literal = Ceradoc::Rst::Model::LiteralBlock.new(content: 'puts 1', language: 'ruby',
                                                      directive: 'code')
      expect(rst(block(literal))).to eq(".. code:: ruby\n\n   puts 1\n")
    end

    it 'emits a doctest block verbatim' do
      doctest = Ceradoc::Rst::Model::DoctestBlock.new(content: ">>> 1\n1")
      expect(rst(block(doctest))).to eq(">>> 1\n1\n")
    end

    it 'emits a directive with options and content' do
      directive = Ceradoc::Rst::Model::Directive.new(
        name: 'note', argument: 'Careful',
        options: [Ceradoc::Rst::Model::DirectiveOption.new(name: 'class', value: 'warn')],
        blocks: [Ceradoc::Rst::Model::Paragraph.new(
          text: 'Body', children: [Ceradoc::Rst::Model::Text.new(text: 'Body')]
        )]
      )
      expect(rst(block(directive))).to eq(".. note:: Careful\n   :class: warn\n\n   Body\n")
    end

    it 'emits footnote, citation, substitution and target definitions' do
      blocks = [
        Ceradoc::Rst::Model::Footnote.new(label: '1', content: 'A note.'),
        Ceradoc::Rst::Model::Citation.new(label: 'CIT', content: 'A citation.'),
        Ceradoc::Rst::Model::SubstitutionDefinition.new(name: 'sub', directive: 'replace',
                                                        argument: 'text'),
        Ceradoc::Rst::Model::Target.new(name: 'ext', uri: 'https://example.com'),
        Ceradoc::Rst::Model::Target.new(name: 'int'),
        Ceradoc::Rst::Model::Comment.new(text: 'a comment')
      ]
      expect(rst(block(*blocks)))
        .to eq(".. [1] A note.\n\n.. [CIT] A citation.\n\n.. |sub| replace:: text\n\n" \
               ".. _ext: https://example.com\n\n.. _int:\n\n.. a comment\n")
    end
  end

  describe 'quoted and line blocks' do
    it 'indents a block quote' do
      quote = Ceradoc::Rst::Model::BlockQuote.new(
        blocks: [Ceradoc::Rst::Model::Paragraph.new(
          text: 'quoted', children: [Ceradoc::Rst::Model::Text.new(text: 'quoted')]
        )]
      )
      expect(rst(block(quote))).to eq("   quoted\n")
    end

    it 'emits a line block' do
      line_block = Ceradoc::Rst::Model::LineBlock.new(
        lines: [
          Ceradoc::Rst::Model::LineBlockLine.new(text: 'one'),
          Ceradoc::Rst::Model::LineBlockLine.new(text: 'two')
        ]
      )
      expect(rst(block(line_block))).to eq("| one\n| two\n")
    end
  end

  describe 'tables' do
    it 'emits a grid table with a header separator' do
      table = Ceradoc::Rst::Model::GridTable.new(
        header_rows: 1,
        rows: [
          Ceradoc::Rst::Model::TableRow.new(header: true, cells: cells(%w[h1 h2])),
          Ceradoc::Rst::Model::TableRow.new(cells: cells(%w[a b]))
        ]
      )
      expect(rst(block(table))).to eq(<<~RST)
        +-----+-----+
        | h1  | h2  |
        +=====+=====+
        | a   | b   |
        +-----+-----+
      RST
    end

    it 'emits a simple table with a header separator' do
      table = Ceradoc::Rst::Model::SimpleTable.new(
        header_rows: 1,
        rows: [
          Ceradoc::Rst::Model::TableRow.new(header: true, cells: cells(%w[c1 c2])),
          Ceradoc::Rst::Model::TableRow.new(cells: cells(%w[d1 d2]))
        ]
      )
      expect(rst(block(table))).to eq(<<~RST)
        ===  ===
        c1   c2
        ===  ===
        d1   d2
        ===  ===
      RST
    end

    it 'emits a grid table cell spanning its columns' do
      spanning = Ceradoc::Rst::Model::TableCell.new(
        text: '1 + 2',
        children: [Ceradoc::Rst::Model::Text.new(text: '1 + 2')],
        colspan: 2
      )
      table = Ceradoc::Rst::Model::GridTable.new(
        rows: [
          Ceradoc::Rst::Model::TableRow.new(cells: cells(%w[a b])),
          Ceradoc::Rst::Model::TableRow.new(cells: [spanning])
        ]
      )
      emitted = rst(block(table))
      expect(emitted).to eq(<<~RST)
        +-----+-----+
        | a   | b   |
        +-----+-----+
        | 1 + 2     |
        +-----+-----+
      RST
      expect(Ceradoc::Rst.parse("#{emitted}\n").blocks.first.rows.last.cells.first.colspan).to eq(2)
    end
  end

  describe 'inline markup' do
    def paragraph(*children)
      Ceradoc::Rst::Model::Paragraph.new(children: children)
    end

    def text(value)
      Ceradoc::Rst::Model::Text.new(text: value)
    end

    it 'emits emphasis, strong and inline literal' do
      nodes = [
        Ceradoc::Rst::Model::Emphasis.new(children: [text('em')]),
        text(' '),
        Ceradoc::Rst::Model::Strong.new(children: [text('st')]),
        text(' '),
        Ceradoc::Rst::Model::Literal.new(text: 'lit')
      ]
      expect(rst(block(paragraph(*nodes)))).to eq("*em* **st** ``lit``\n")
    end

    it 'emits interpreted text with and without a role' do
      with_role = Ceradoc::Rst::Model::InterpretedText.new(role: 'ref', text: 'label')
      plain = Ceradoc::Rst::Model::InterpretedText.new(text: 'plain')
      expect(rst(block(paragraph(with_role, text(' '), plain)))).to eq(":ref:`label` `plain`\n")
    end

    it 'emits an embedded-URI reference, a phrase reference and an anonymous one' do
      nodes = [
        Ceradoc::Rst::Model::Reference.new(text: 'Python', target: 'https://python.org'),
        text(' '),
        Ceradoc::Rst::Model::Reference.new(text: 'phrase'),
        text(' '),
        Ceradoc::Rst::Model::Reference.new(text: 'anon', anonymous: true)
      ]
      expect(rst(block(paragraph(*nodes))))
        .to eq("`Python <https://python.org>`_ `phrase`_ `anon`__\n")
    end

    it 'emits footnote, citation and substitution references and an inline target' do
      nodes = [
        Ceradoc::Rst::Model::FootnoteReference.new(label: '1'),
        text(' '),
        Ceradoc::Rst::Model::CitationReference.new(label: 'CIT'),
        text(' '),
        Ceradoc::Rst::Model::SubstitutionReference.new(name: 'sub'),
        text(' '),
        Ceradoc::Rst::Model::InlineTarget.new(name: 'anchor')
      ]
      expect(rst(block(paragraph(*nodes)))).to eq("[1]_ [CIT]_ |sub| _`anchor`\n")
    end

    it 'escapes markup characters in literal text' do
      expect(rst(block(paragraph(text('Not emphasis: *stars* stay literal.')))))
        .to eq("Not emphasis: \\*stars\\* stay literal.\n")
    end

    it 'round-trips escaped literal text as plain text' do
      emitted = rst(block(paragraph(text('Not emphasis: *stars* stay literal.'))))
      parsed = Ceradoc::Rst.parse(emitted)
      expect(parsed.blocks.first.children).to eq(
        [Ceradoc::Rst::Model::Text.new(text: 'Not emphasis: *stars* stay literal.')]
      )
    end
  end

  def cells(values)
    values.map { |value| Ceradoc::Rst::Model::TableCell.new(text: value) }
  end
end
