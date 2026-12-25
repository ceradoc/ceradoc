# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::AsciiDoc::Model::DataSerialization do
  it 'round-trips Title with both String and TextElement content' do
    string_title = Ceradoc::AsciiDoc::Model::Title.new(content: 'Setup', level_int: 1)
    reloaded = Ceradoc::AsciiDoc::Model::Title.from_json(string_title.to_json)
    expect(reloaded).to eq(string_title)

    element_title = Ceradoc::AsciiDoc::Model::Title.new(
      content: Ceradoc::AsciiDoc::Model::TextElement.new(content: ['Docker']),
      level_int: 0
    )
    expect(Ceradoc::AsciiDoc::Model::Title.from_json(element_title.to_json)).to eq(element_title)
  end

  it 'round-trips List::Item with collection content, nil line_break, and polymorphic nested list' do
    doc = Ceradoc::AsciiDoc.parse("* first\n** nested\n* second\n")
    reloaded = Ceradoc::AsciiDoc::Model::Document.from_json(doc.to_json)
    expect(reloaded).to eq(doc)

    item = reloaded.sections.first.items.first
    expect(item.nested).to be_a(Ceradoc::AsciiDoc::Model::List::Unordered)
    expect(reloaded.sections.first.items.last.nested).to be_nil
  end

  it 'round-trips Section#contents with heterogeneous block types and Image::BlockImage attributes' do
    input = <<~ADOC
      = Doc

      == Setup

      Intro paragraph.

      [source,ruby]
      ----
      puts 1
      ----

      image::diagram.png[Architecture]
    ADOC
    doc = Ceradoc::AsciiDoc.parse(input)
    reloaded = Ceradoc::AsciiDoc::Model::Document.from_json(doc.to_json)
    expect(reloaded).to eq(doc)

    section = reloaded.sections.find { |s| s.is_a?(Ceradoc::AsciiDoc::Model::Section) }
    expect(section.contents.map(&:class)).to include(
      Ceradoc::AsciiDoc::Model::Paragraph,
      Ceradoc::AsciiDoc::Model::Block::SourceCode,
      Ceradoc::AsciiDoc::Model::Image::BlockImage
    )
  end

  it 'coerces stacked paragraph attribute lists into a single AttributeList' do
    input = "[.lead]\n[role=note]\nStacked paragraph.\n"
    doc = Ceradoc::AsciiDoc.parse(input)
    para = doc.sections.first
    expect(para.attributes).to be_a(Ceradoc::AsciiDoc::Model::AttributeList)
    expect(Ceradoc::AsciiDoc::Model::Document.from_json(doc.to_json)).to eq(doc)
  end

  it 'round-trips document attributes through the generated mapping' do
    # A hand-rolled DocumentAttributes#to_hash used to shadow the
    # lutaml-model one, so the loader silently dropped every attribute.
    doc = Ceradoc::AsciiDoc.parse("= Title\n:author: Jane\n:email: jane@example.com\n\nBody.\n")
    expect(doc.document_attributes.get_attribute('author')).to eq('Jane')

    reloaded = Ceradoc::AsciiDoc::Model::Document.from_json(doc.to_json)
    expect(reloaded).to eq(doc)
    expect(reloaded.document_attributes.get_attribute('author')).to eq('Jane')
    expect(reloaded.document_attributes.get_attribute('email')).to eq('jane@example.com')
  end
end
