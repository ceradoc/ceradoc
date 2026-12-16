# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/asciidoc'

RSpec.describe 'AsciiDoc fidelity round trips' do
  def serialize_round_trip(text)
    core = Ceradoc.parse(text, format: :asciidoc)
    first = Ceradoc.serialize(core, to: :asciidoc)
    second = Ceradoc.serialize(Ceradoc.parse(first, format: :asciidoc), to: :asciidoc)
    expect(second).to eq(first)
    first
  end

  it 're-emits a styled inline span from its CoreModel SpanElement' do
    expect(serialize_round_trip("A [smallcap]#standard# span.\n"))
      .to eq('A [smallcap]#standard# span.')
  end

  it 'keeps stem markup inside a footnote through its inline children' do
    expect(serialize_round_trip("footnote:[The time stem:[t_90] was estimated.]\n"))
      .to eq('footnote:[The time stem:[t_90] was estimated.]')
  end

  it 'terminates a block image line before the next paragraph' do
    output = serialize_round_trip("image::x.png[]\n\nNext paragraph.\n")

    expect(output).to include("image::x.png[]\nNext paragraph.")
  end

  it 'keeps the asciidoc cell style and its block list content' do
    text = "|===\n.3+a| Extraneous:\n\n* organic\n* inorganic\n4+|\n|===\n"
    output = serialize_round_trip(text)

    expect(output).to include('.3+a| Extraneous:')
    expect(output).to include('* organic')
  end

  it 'parses a section attribute list placed before its anchor' do
    output = serialize_round_trip("[%inline-header]\n[[id]]\n=== Heading\n\nBody\n")

    expect(output).to include("[%inline-header]\n=== Heading")
    expect(output).not_to include("\n%inline-header]")
  end

  it 're-emits a [stem] block through a pass block' do
    output = serialize_round_trip("[stem]\n++++\nw = x\n++++\n")

    expect(output).to include("[stem]\n++++\nw = x\n++++")
  end

  it 'folds escaped-delimiter fragments back into one text run' do
    core = Ceradoc.parse("a \\^h b\n", format: :asciidoc)
    texts = core.children.first.children.map do |child|
      child.is_a?(Ceradoc::CoreModel::TextContent) ? child.text : nil
    end

    expect(texts).to eq(['a ^h b'])
    expect(serialize_round_trip("a \\^h b\n")).to eq('a \\^h b')
  end

  it 're-emits a multi-paragraph block admonition as a delimited block' do
    output = serialize_round_trip("[IMPORTANT]\n====\nOne.\n\nTwo.\n====\n")

    expect(output).to include("[IMPORTANT]\n====\nOne.\n\nTwo.\n====")
  end

  it 'round-trips a table cell content collection containing a list through JSON' do
    cell = Ceradoc::AsciiDoc::Model::TableCell.new(
      content: [
        Ceradoc::AsciiDoc::Model::TextElement.new(content: 'Extraneous:'),
        Ceradoc::AsciiDoc::Model::List::Unordered.new(
          items: [Ceradoc::AsciiDoc::Model::List::Item.new(marker: '*')]
        )
      ]
    )
    loaded = Ceradoc::AsciiDoc::Model::TableCell.from_json(cell.to_json)

    expect(loaded.content.map(&:class))
      .to eq([Ceradoc::AsciiDoc::Model::TextElement, Ceradoc::AsciiDoc::Model::List::Unordered])
  end
end
