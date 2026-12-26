# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Formatter::Markdown do
  let(:formatter) { described_class.new }
  let(:fixture_path) { File.expand_path('../../fixtures/markdown/document.md', __dir__) }
  let(:fixture_paths) { [fixture_path] }
  let(:fixture) { File.read(fixture_path) }

  it 'is reached through the formatter framework' do
    expect(Ceradoc::Formatter.for_format(:markdown)).to eq(described_class)
    expect(Ceradoc::Formatter.for_format('md')).to eq(described_class)
  end

  it 'is the format module own formatter' do
    expect(Ceradoc::Markdown.format(fixture)).to eq(formatter.call(fixture))
  end

  describe 'idempotence' do
    it 'is a fixed point on the fixture' do
      once = formatter.call(fixture)

      expect(formatter.call(once)).to eq(once)
    end

    it 'is a fixed point on messy blank-line runs' do
      text = "# T\n\n\n\npara\n\n\n\n> quote\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
    end

    it 'is a fixed point on a loose list' do
      text = "para\n\n- a\n\n\n- b\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
    end

    it 'is a fixed point around a fenced code block' do
      text = "```ruby\nputs 1\n\n\nputs 2\n```\n\n\n\npara\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
    end
  end

  describe 'the layout policy' do
    it 'collapses a run of blank lines between blocks to one' do
      formatted = formatter.call("# T\n\n\n\npara\n")

      expect(formatted).to eq("# T\n\npara\n")
    end

    it 'ends the file with exactly one newline' do
      expect(formatter.call("# T\n\npara\n\n\n\n")).to eq("# T\n\npara\n")
    end

    it 'keeps the blank lines inside a fenced code block' do
      formatted = formatter.call("```ruby\na\n\n\nb\n```\n")

      expect(formatted).to include("a\n\n\nb\n")
    end

    it 'keeps the blank lines inside a tilde fence' do
      formatted = formatter.call("~~~\na\n\n\nb\n~~~\n")

      expect(formatted).to include("a\n\n\nb\n")
    end

    it 'keeps the blank lines inside an indented code block' do
      # The serializer spells an indented code block as a fence; the blanks
      # inside it are content and survive either spelling.
      formatted = formatter.call("para\n\n    a\n\n\n    b\n")

      expect(formatted).to include("a\n\n\nb\n")
    end

    it 'keeps the blank run that makes a list loose' do
      formatted = formatter.call("para\n\n- a\n\n\n- b\n")

      expect(formatted).to include("- a\n\n\n- b\n")
    end
  end

  describe 'meaning preservation' do
    # The layout policy is the formatter's whole contribution, so this is the
    # assertion that isolates it: beyond what the serializer's canonical
    # output already does, formatting changes no model.
    it 'changes no model beyond what serialization already does' do
      fixture_paths.each do |path|
        text = File.read(path)
        canonical = Ceradoc::Markdown.serialize(Ceradoc::Markdown.parse(text))
        expect(Ceradoc::Markdown.parse(formatter.call(text))).to eq(Ceradoc::Markdown.parse(canonical)),
                                                                 "the layout changed the model: #{path}"
      end
    end

    it 'parses the formatted canonical text back to the same model' do
      once = formatter.call(fixture)

      expect(Ceradoc::Markdown.parse(formatter.call(once))).to eq(Ceradoc::Markdown.parse(once))
    end
  end

  describe 'format(model)' do
    it 'serializes a format model directly' do
      model = Ceradoc::Markdown.parse(fixture)

      expect(formatter.format(model)).to eq(formatter.call(fixture))
    end
  end
end
