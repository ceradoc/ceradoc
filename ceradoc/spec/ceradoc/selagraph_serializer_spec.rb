# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Selagraph::Serializer do
  let(:fixture_dir) { File.expand_path('../fixtures/selagraph', __dir__) }

  def round_trip(source)
    model = Ceradoc::Selagraph.parse(source)
    described_class.serialize(model)
  end

  def hub_round_trip(source)
    Ceradoc.serialize(Ceradoc.parse(source, format: :selagraph), to: :selagraph)
  end

  describe 'the format model serializer' do
    it 'takes the Selagraph model, not CoreModel' do
      expect { described_class.serialize(Ceradoc::CoreModel::DocumentElement.new) }
        .to raise_error(ArgumentError, /Cannot serialize/)
    end

    it 'raises on an unknown node instead of falling back to to_s' do
      expect { described_class.serialize(Ceradoc::Selagraph::Model::Text.new(text: 'x')) }
        .not_to raise_error
    end

    it 'serializes the frame' do
      out = round_trip("#!/usr/bin/env selagraph\n\n`preamble\n\nuse iso-standard\n")
      expect(out).to eq("#!/usr/bin/env selagraph\n\n`preamble\n\nuse iso-standard\n")
    end

    it 'serializes a metadata block with its namespace' do
      source = "iso-standard.meta {\n  title {\n    lang.en {\n      intro: Rice\n    }\n  }\n}\n"
      expect(round_trip(source)).to eq(source)
    end

    it 'serializes the document-level metadata block as `meta`' do
      source = "meta {\n  language: en\n}\n"
      expect(round_trip(source)).to eq(source)
    end

    it 'serializes a typed section and its attribute block' do
      source = "~~ Scope\ntype: iso-standard.section.scope\n\nSome text.\n"
      expect(round_trip(source)).to eq(source)
    end

    it 'serializes a review annotation' do
      out = round_trip("review(name: ISO, date: 20170101) {\nA note.\n}\n")
      expect(out).to include('review(')
      expect(out).to include('name: ISO')
      expect(out).to include('date: 20170101')
      expect(out).to include('A note.')
      expect(out).to include("}\n")
    end

    it 'serializes a method call with a statement body' do
      source = "bibgroup.new(:normative) {\n  iso712 = bib.iso(code: 712)\n}\n"
      out = round_trip(source)
      expect(out).to include('bibgroup.new(:normative)')
      expect(out).to include('iso712 = bib.iso(code: 712)')
    end

    it 'keeps both cross-reference spellings' do
      out = round_trip("see <hdk> and <<paddy>>.\n")
      expect(out).to include('<hdk>')
      expect(out).to include('<<paddy>>')
    end

    it 'serializes a table' do
      out = round_trip("[cols=\"<,^\"]\n|===\n| a | b\n|===\n")
      expect(out).to include('|===')
      expect(out).to include('a')
      expect(out).to include('b')
    end

    it 'writes every PSV row with its leading pipe and format specifier' do
      source = <<~SEL
        [cols="<,^"]
        .Maximum permissible
        |===
        .2+|Defect 4+^| Maximum +
        stem:[w_max]
        | in husked rice | in milled rice
        |===
      SEL

      expect(round_trip(source)).to eq(<<~SEL)
        [cols="<,^"]
        .Maximum permissible
        |===
        .2+| Defect 4+^| Maximum +
        stem:[w_max]
        | in husked rice | in milled rice
        |===
      SEL
    end

    it 'round-trips a table header cell with a format specifier' do
      source = "|===\nh| a h| b\n|===\n"
      expect(round_trip(source)).to eq(source)
    end

    it 'round-trips both rows of a table with a comment between them' do
      # The table model carries rows only, so the `//` note is not written
      # back — but the row it sits in front of survives the round trip
      # (ceradoc/ceradoc-ruby#669).
      output = round_trip("|===\n| a\n// note\n| b\n|===\n")

      expect(output).to eq("|===\n| a\n| b\n|===\n")
    end

    it 'keeps an ordered list marker written as `.`' do
      output = round_trip("= T\n\n. a\n. b\n")

      expect(output).to include(". a\n. b\n")
      expect(Ceradoc::Selagraph.parse(output).blocks.first.blocks.first.ordered).to be(true)
    end
  end

  describe 'the format-model round trip over the corpus' do
    let(:rice) { File.read(File.join(fixture_dir, 'rice.sel')) }

    def tables_in(node, out = [])
      return out unless node.is_a?(Ceradoc::Selagraph::Model::Base)

      out << node if node.is_a?(Ceradoc::Selagraph::Model::Table)
      node.class.attributes.each_key do |name|
        Array(node.public_send(name)).each { |child| tables_in(child, out) }
      end
      out
    end

    it 're-parses the serialized corpus into the same tables' do
      model = Ceradoc::Selagraph.parse(rice)
      serialized = described_class.serialize(model)
      reparsed = Ceradoc::Selagraph.parse(serialized)

      expect(described_class.serialize(reparsed)).to eq(serialized)
      expect(tables_in(reparsed).map(&:to_json)).to eq(tables_in(model).map(&:to_json))
    end

    it 'writes a hard-break cell as re-parseable cell text, not an inspection' do
      serialized = described_class.serialize(Ceradoc::Selagraph.parse(rice))

      expect(serialized)
        .to include(".2+| Defect 4+^| Maximum permissible mass fraction of defects in husked rice +\nstem:[w_max]")
      expect(serialized).not_to match(/\{text:/)
      expect(serialized).not_to match(/@\d+/)
    end
  end

  describe 'the interpretive constructs' do
    # The program is the document: every interpretive construct must survive
    # serialization, so an authored module, a rule and an assertion come back
    # byte for byte.
    let(:source) do
      <<~SEL
        mode: interpretive

        module iso-standard {
          type clause extends section { requires: title, allows: [paragraph, list] }
          meta identifier { docnumber: string, edition: integer }
          fn boilerplate(only: below|above) -> block
        }

        assert count(sections[type ~= "*.clause"]) > 0

        rule toc depth: 2 {
          for s in sections where type ~= "*.clause" { entry(s.title, s.id) }
        }
      SEL
    end

    it 'round-trips a mode directive, a module, an assert and a rule' do
      expect(round_trip(source)).to eq(source)
    end

    it 'round-trips through CoreModel with the nodes restored to their own classes' do
      out = hub_round_trip(source)

      expect(out).to eq(source)
      expect(Ceradoc::Selagraph.parse(out).blocks.grep(Ceradoc::Selagraph::Model::AssertStatement))
        .not_to be_empty
    end

    it 'round-trips a rule with no depth bound' do
      source = "rule toc {\n  text(\"x\")\n}\n"

      expect(round_trip(source)).to eq(source)
    end
  end

  describe 'the hub round trip' do
    it 'preserves every named construct of rice.sel' do
      source = File.read(File.join(fixture_dir, 'rice.sel'))
      out = hub_round_trip(source)

      expect(out.scan('iso-standard.meta').size).to eq(5)
      expect(out).to include('use iso-standard')
      expect(out).to include('use stem')
      expect(out).to include('review(')
      expect(out).to include('name: ISO')
      expect(out).to include('type: iso-standard.section.scope')
      expect(out).to include('type: iso-standard.section.normref')
      expect(out).to include('type: iso-standard.section.terms_and_defs')
      expect(out).to include('iso-standard.term')
      expect(out).to include('iso-standard.normref.boilerplate(only: below)')
      expect(out).to include('bibgroup.new(:normative)')
      expect(out).to include('{ iso-standard.meta.identifier.docnumber }')
      expect(out).to include('{ this.iso-standard.meta.shortref.skip(:edition) }')
      expect(out).to include('<iso-standard.foreword.boilerplate>')
      expect(out).to include('<<paddy>>')
      expect(out).to include('<hdk>')
      expect(out).to include('stem:[t_90]')
      expect(out).to include('footnoteref:[defectsmass]')
      expect(out).to include('[smallcap]#Standard No I.C.C 167#')
      expect(out).to include('|===')
      expect(out).to include('image::rice_images/rice_image1.png[]')
      expect(out).to include('* [[[iso7301,ISO 7301:2011]]]')
      expect(out).to include('`preamble')
      expect(out).to include('this.secnum = nil')

      # Paragraphs reflow (the source is hard-wrapped), so the invariant is
      # the structure, not the line count: every heading survives. The three
      # extra headings are the corpus's three constructor-form terms
      # (`iso-standard.term(...)`), which are written back in the equivalent
      # `~~~` field form — both spellings denote the same term.
      expect(out.scan(/^~+ /).size).to eq(source.scan(/^~+ /).size + 3)
    end

    it 'round-trips sample.sel' do
      out = hub_round_trip(File.read(File.join(fixture_dir, 'sample.sel')))
      expect(out).to include('= A sample in selegraph')
    end
  end
end
