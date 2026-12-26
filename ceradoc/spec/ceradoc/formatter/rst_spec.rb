# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/rst'

RSpec.describe Ceradoc::Formatter::Rst do
  let(:formatter) { described_class.new }
  let(:fixture_paths) do
    Dir[File.expand_path('../../fixtures/rst/*.rst', __dir__)]
  end
  let(:fixture) { File.read(fixture_paths.first) }

  it 'is reached through the formatter framework' do
    expect(Ceradoc::Formatter.for_format(:rst)).to eq(described_class)
    expect(Ceradoc::Formatter.for_format('restructuredtext')).to eq(described_class)
  end

  it 'is the format module own formatter' do
    expect(Ceradoc::Rst.format(fixture)).to eq(formatter.call(fixture))
  end

  describe 'idempotence' do
    it 'is a fixed point on every RST fixture' do
      fixture_paths.each do |path|
        once = formatter.call(File.read(path))
        expect(formatter.call(once)).to eq(once), "not a fixed point: #{path}"
      end
    end

    it 'is a fixed point on messy blank-line runs' do
      text = "Title\n=====\n\n\n\npara\n\n\n\n.. note:: hi\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
    end
  end

  describe 'the layout policy' do
    it 'collapses a run of blank lines between blocks to one' do
      formatted = formatter.call("Title\n=====\n\n\n\npara\n")

      expect(formatted).to eq("Title\n=====\n\npara\n")
    end

    it 'ends the file with exactly one newline' do
      expect(formatter.call("Title\n=====\n\npara\n\n\n\n")).to eq("Title\n=====\n\npara\n")
    end

    it 'keeps the blank line inside an indented directive body' do
      formatted = formatter.call("Title\n=====\n\n.. code-block:: ruby\n\n   a\n\n   b\n")

      expect(formatted).to include(".. code-block:: ruby\n\n   a\n\n   b\n")
    end

    it 're-derives the title underline to the title length' do
      title = 'A Title Longer Than Its Underline'
      formatted = formatter.call("#{title}\n===\n\npara\n")

      expect(formatted).to eq("#{title}\n#{'=' * title.length}\n\npara\n")
    end
  end

  describe 'meaning preservation' do
    # The layout policy is the formatter's whole contribution, so this is the
    # assertion that isolates it: beyond what the serializer's canonical
    # output already does, formatting changes no model.
    it 'changes no model beyond what serialization already does' do
      fixture_paths.each do |path|
        text = File.read(path)
        canonical = Ceradoc::Rst.serialize(Ceradoc::Rst.parse(text))
        expect(Ceradoc::Rst.parse(formatter.call(text))).to eq(Ceradoc::Rst.parse(canonical)),
                                                            "the layout changed the model: #{path}"
      end
    end

    it 'parses the formatted canonical text back to the same model' do
      once = formatter.call(fixture)

      expect(Ceradoc::Rst.parse(formatter.call(once))).to eq(Ceradoc::Rst.parse(once))
    end
  end

  describe 'format(model)' do
    it 'serializes a format model directly' do
      expect(formatter.format(Ceradoc::Rst.parse(fixture))).to eq(formatter.call(fixture))
    end
  end
end
