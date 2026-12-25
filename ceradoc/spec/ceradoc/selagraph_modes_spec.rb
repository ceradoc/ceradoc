# frozen_string_literal: true

require 'spec_helper'

# Selagraph modes (#630 layer 1): a document declares whether it computes.
# `mode: interpretive` turns on evaluation; absent — or `mode: markup`, the
# default — every interpretive construct is literal text and nothing
# evaluates.
RSpec.describe 'Selagraph modes' do
  def parse(source)
    Ceradoc::Selagraph.parse(source)
  end

  def serialize(source)
    Ceradoc::Selagraph::Serializer.serialize(parse(source))
  end

  def evaluate(source)
    Ceradoc::Selagraph.evaluate(source)
  end

  describe 'the mode directive' do
    it 'defaults to markup when the document declares no mode' do
      document = parse("~~ Scope\n\nText.\n")

      expect(document.mode).to eq('markup')
      expect(document.interpretive?).to be(false)
      expect(document.mode_directive).to be_nil
    end

    it 'reads `mode: interpretive` as a typed directive' do
      document = parse("mode: interpretive\n\n~~ Scope\n\nText.\n")
      directive = document.blocks.first

      expect(directive).to be_a(Ceradoc::Selagraph::Model::ModeDirective)
      expect(directive.mode).to eq('interpretive')
      expect(document.mode).to eq('interpretive')
      expect(document.interpretive?).to be(true)
    end

    it 'reads an explicit `mode: markup`' do
      expect(parse("mode: markup\n\nText.\n").mode).to eq('markup')
    end

    it 'finds a directive written under a document title' do
      document = parse("= Title\n\nmode: interpretive\n\nText.\n")

      expect(document.mode).to eq('interpretive')
    end

    it 'round-trips through the serializer' do
      source = "mode: interpretive\n\nText.\n"

      expect(serialize(source)).to eq(source)
    end

    it 'round-trips through CoreModel as document metadata' do
      source = "mode: interpretive\n\nText.\n"
      core = Ceradoc::Selagraph.parse_to_core(source)
      rebuilt = Ceradoc::Selagraph::Transform::FromCoreModel.transform(core)

      expect(core.attributes['selagraph.mode']).to eq('interpretive')
      expect(rebuilt.blocks.first).to be_a(Ceradoc::Selagraph::Model::ModeDirective)
      expect(Ceradoc.convert(source, from: :selagraph, to: :selagraph)).to include('mode: interpretive')
    end
  end

  describe 'markup mode' do
    let(:source) do
      <<~SEL
        mode: markup

        ~~ Scope
        Braces { stay } and (parens) and ~tilde~ and the ~= operator.

        assert nothing evaluates

        rule toc {
          for s in sections where type ~= "*.clause" { entry(s.title, s.id) }
        }
      SEL
    end

    it 'parses `{`, `(` and `~` literally and round-trips them unchanged' do
      expect(serialize(source)).to eq(source)
    end

    it 'evaluates nothing' do
      result = evaluate(source)

      expect(result.mode).to eq('markup')
      expect(result.diagnostics).to be_empty
      expect(result.assertions).to be_empty
    end

    it 'returns the document as it was parsed' do
      result = evaluate(source)

      expect(Ceradoc::Selagraph::Serializer.serialize(result.document)).to eq(source)
    end

    it 'leaves an interpolation in place instead of evaluating it' do
      text = "Braces { count(sections) } stay literal.\n"
      result = evaluate(text)

      expect(result.diagnostics).to be_empty
      expect(Ceradoc::Selagraph::Serializer.serialize(result.document)).to eq(text)
    end

    it 'treats a document without a directive as markup' do
      text = "~~ Scope\nA call iso-standard.normref.boilerplate(only: below) stays.\n"
      result = evaluate(text)

      expect(result.mode).to eq('markup')
      expect(Ceradoc::Selagraph::Serializer.serialize(result.document)).to eq(text)
    end
  end
end
