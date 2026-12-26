# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/selagraph'

RSpec.describe Ceradoc::Formatter::Selagraph do
  let(:formatter) { described_class.new }
  let(:fixture_paths) do
    Dir[File.expand_path('../../fixtures/selagraph/*.sel', __dir__)]
  end
  let(:fixture) { File.read(fixture_paths.first) }

  it 'is reached through the formatter framework' do
    expect(Ceradoc::Formatter.for_format(:selagraph)).to eq(described_class)
    expect(Ceradoc::Formatter.for_format('sel')).to eq(described_class)
  end

  it 'is the format module own formatter' do
    expect(Ceradoc::Selagraph.format(fixture)).to eq(formatter.call(fixture))
  end

  describe 'idempotence' do
    it 'is a fixed point on every Selagraph fixture' do
      fixture_paths.each do |path|
        once = formatter.call(File.read(path))
        expect(formatter.call(once)).to eq(once), "not a fixed point: #{path}"
      end
    end

    it 'is a fixed point on messy blank-line runs' do
      text = "~~ Doc\n\n\n\none\n\n\n\ntwo\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
    end
  end

  describe 'the layout policy' do
    it 'collapses a run of blank lines between blocks to one' do
      formatted = formatter.call("~~ Doc\n\n\n\none\n\n\n\ntwo\n")

      expect(formatted).to eq("~~ Doc\none\n\ntwo\n")
    end

    it 'ends the file with exactly one newline' do
      expect(formatter.call("~~ Doc\none\n\ntwo\n\n\n\n")).to eq("~~ Doc\none\n\ntwo\n")
    end

    it 'is a fixed point when a delimited block carries blank lines' do
      text = "~~ Doc\n\n--\na\n\n\nb\n--\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
      expect(once).to include("--\na\nb\n--\n")
    end

    it 'is a fixed point when a passthrough block carries blank lines' do
      text = "~~ Doc\n\n++++\na\n\n\nb\n++++\n"
      once = formatter.call(text)

      expect(formatter.call(once)).to eq(once)
      expect(once).to include("++++\na\nb\n++++\n")
    end
  end

  describe 'meaning preservation' do
    # The layout policy is the formatter's whole contribution, so this is the
    # assertion that isolates it: beyond what the serializer's canonical
    # output already does, formatting changes no model.
    it 'changes no model beyond what serialization already does' do
      fixture_paths.each do |path|
        text = File.read(path)
        canonical = Ceradoc::Selagraph.serialize(Ceradoc::Selagraph.parse(text))
        expect(Ceradoc::Selagraph.parse(formatter.call(text))).to eq(Ceradoc::Selagraph.parse(canonical)),
                                                                  "the layout changed the model: #{path}"
      end
    end

    it 'parses the formatted canonical text back to the same model' do
      once = formatter.call(fixture)

      expect(Ceradoc::Selagraph.parse(formatter.call(once))).to eq(Ceradoc::Selagraph.parse(once))
    end
  end

  describe 'format(model)' do
    it 'serializes a format model directly' do
      expect(formatter.format(Ceradoc::Selagraph.parse(fixture))).to eq(formatter.call(fixture))
    end
  end
end
