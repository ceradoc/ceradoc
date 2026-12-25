# frozen_string_literal: true

require 'spec_helper'

# Selagraph 1, edition 4 markup-mode constructs (#638): a typed block and
# its field lines and components, a localization variant, and a term body.
# Each construct parses into a typed model node, round-trips byte-for-byte
# through the format model, and survives the hub (format model → CoreModel →
# format model).
RSpec.describe 'Selagraph edition 4 markup constructs' do
  def parse(source)
    Ceradoc::Selagraph.parse(source)
  end

  def serialize(model)
    Ceradoc::Selagraph::Serializer.serialize(model)
  end

  def to_core(source)
    Ceradoc::Selagraph::Transform::ToCoreModel.transform(parse(source))
  end

  def hub(source)
    core = to_core(source)
    serialize(Ceradoc::Selagraph::Transform::FromCoreModel.transform(core))
  end

  def element_attributes(node)
    Array(node.element_attributes).map { |attribute| [attribute.name, attribute.value] }
  end

  describe 'a typed block' do
    let(:source) do
      <<~SEL
        [type: iso-standard.requirement]
        ~~~~
        obligation: normative
        subject: milled rice

        The mass fraction of moisture shall not be greater than 15 %.
        ~~~~
      SEL
    end
    let(:block) { parse(source).blocks.first }

    it 'parses as a typed block whose field lines fill its slots' do
      expect(block).to be_a(Ceradoc::Selagraph::Model::DelimitedBlock)
      expect(block.delimiter).to eq('~~~~')
      expect(block.semantic_type).to eq('iso-standard.requirement')
      expect(block.declarations.map { |declaration| [declaration.key, declaration.value] })
        .to eq([['type', 'iso-standard.requirement']])
      expect(block.fields.map { |field| [field.name, field.value] })
        .to eq([['obligation', 'normative'], ['subject', 'milled rice']])
      expect(block.blocks.map(&:class)).to eq([Ceradoc::Selagraph::Model::Paragraph])
    end

    it 'round-trips byte-for-byte through the format model' do
      expect(serialize(parse(source))).to eq(source)
    end

    it 'survives the hub with its type, its fields and its content' do
      node = to_core(source).children.first

      expect(node).to be_a(Ceradoc::CoreModel::OpenBlock)
      expect(node.delimiter_type).to eq('~~~~')
      expect(element_attributes(node)).to eq([['type', 'iso-standard.requirement'],
                                              ['obligation', 'normative'],
                                              ['subject', 'milled rice']])
      expect(node.children.first).to be_a(Ceradoc::CoreModel::ParagraphBlock)
      expect(hub(source)).to eq(source)
    end

    it 'keeps the content of an unattributed delimited block through the hub' do
      expect(hub("----\nhello\n----\n")).to eq("----\nhello\n----\n")
      expect(hub("====\nnote text\n====\n")).to eq("====\nnote text\n====\n")
    end

    it 'reads a declaration list that shares its line with AsciiDoc attributes' do
      source = "[type: iso-standard.note, role=note]\nTexte.\n"
      block = parse(source).blocks.first

      expect(block.semantic_type).to eq('iso-standard.note')
      expect(block.block_attributes).to eq(['type: iso-standard.note, role=note'])
      expect(serialize(parse(source))).to eq(source)
    end
  end

  describe 'a typed block with components' do
    let(:source) do
      <<~SEL
        [type: iso-standard.requirement]
        ~~~~
        obligation: normative

        [type: iso-standard.requirement.specification]
        ~~~~~
        The mass fraction of moisture shall not be greater than 15 %.
        ~~~~~

        [type: iso-standard.requirement.verification]
        ~~~~~
        Determine the mass fraction of moisture.
        ~~~~~
        ~~~~
      SEL
    end
    let(:outer) { parse(source).blocks.first }
    let(:components) { outer.blocks.grep(Ceradoc::Selagraph::Model::DelimitedBlock) }

    it 'reads a nested typed block as a component of the enclosing one' do
      expect(outer.semantic_type).to eq('iso-standard.requirement')
      expect(outer.fields.map { |field| [field.name, field.value] })
        .to eq([%w[obligation normative]])
      expect(components.map(&:semantic_type))
        .to eq(['iso-standard.requirement.specification', 'iso-standard.requirement.verification'])
      expect(components.map(&:delimiter)).to eq(%w[~~~~~ ~~~~~])
      expect(components.flat_map(&:blocks).map(&:class))
        .to eq([Ceradoc::Selagraph::Model::Paragraph, Ceradoc::Selagraph::Model::Paragraph])
    end

    it 'round-trips byte-for-byte through the format model and the hub' do
      expect(serialize(parse(source))).to eq(source)
      expect(hub(source)).to eq(source)
    end

    it 'keeps the component under the requirement in the hub' do
      outer_node = to_core(source).children.first
      nested = outer_node.children.grep(Ceradoc::CoreModel::OpenBlock)

      expect(outer_node).to be_a(Ceradoc::CoreModel::OpenBlock)
      expect(nested.map { |node| element_attributes(node).find { |name, _| name == 'type' }&.last })
        .to eq(['iso-standard.requirement.specification', 'iso-standard.requirement.verification'])
    end
  end

  describe 'a localization variant' do
    let(:source) do
      <<~SEL
        [lang: fr, script: latn, tag: moisture, type: iso-standard.note]
        ====
        La fraction massique d'humidité ne doit pas dépasser 15 %.
        ====
      SEL
    end
    let(:block) { parse(source).blocks.first }

    it 'carries lang, script and tag as typed data' do
      expect(block.lang).to eq('fr')
      expect(block.script).to eq('latn')
      expect(block.tag).to eq('moisture')
      expect(block.semantic_type).to eq('iso-standard.note')
    end

    it 'round-trips byte-for-byte through the format model and the hub' do
      expect(serialize(parse(source))).to eq(source)
      expect(hub(source)).to eq(source)
    end

    it 'reaches the hub as typed element attributes with the fence intact' do
      node = to_core(source).children.first

      expect(node).to be_a(Ceradoc::CoreModel::LiteralBlock)
      expect(node.delimiter_type).to eq('====')
      expect(element_attributes(node)).to eq([['lang', 'fr'], ['script', 'latn'],
                                              ['tag', 'moisture'], ['type', 'iso-standard.note']])
    end

    it 'carries a declaration list on any block, not only on a fence' do
      source = "[lang: fr, type: iso-standard.figure]\nimage::rice_images/rice_image1.png[]\n"

      expect(serialize(parse(source))).to eq(source)
      expect(hub(source)).to eq(source)
    end
  end

  describe 'a section localization variant' do
    let(:source) do
      "~~ Portée\nlang: fr\nscript: latn\ntag: scope\ntype: iso-standard.section.scope\n\nTexte.\n"
    end
    let(:section) { parse(source).blocks.first }

    it 'reads lang, script and tag off the section declaration list' do
      expect([section.lang, section.script, section.tag, section.semantic_type])
        .to eq(['fr', 'latn', 'scope', 'iso-standard.section.scope'])
    end

    it 'round-trips byte-for-byte through the format model and the hub' do
      expect(serialize(parse(source))).to eq(source)
      expect(hub(source)).to eq(source)
    end
  end

  describe 'the lang argument of a module function' do
    let(:source) { "iso-standard.normref.boilerplate(only: below, lang: fr)\n" }
    let(:call) { parse(source).blocks.first }

    it 'is carried as a named argument' do
      expect(call.arguments.map { |argument| [argument.name, argument.value] })
        .to eq([%w[only below], %w[lang fr]])
    end

    it 'round-trips byte-for-byte through the format model and the hub' do
      expect(serialize(parse(source))).to eq(source)
      expect(hub(source)).to eq(source)
    end
  end

  describe 'a term body' do
    let(:source) do
      <<~SEL
        ~~ Terms and Definitions
        type: iso-standard.section.terms_and_defs

        ~~~ HDK
        r: hdk
        def: kernel, whole or broken, which has changed its normal colour

        NOTE: This category includes whole or broken kernels.

        ~~~ husked rice yield
        amount of husked rice obtained from paddy
      SEL
    end
    let(:terms) { parse(source).blocks.first.blocks.grep(Ceradoc::Selagraph::Model::Term) }

    it 'keeps a term definitions and notes under the term' do
      hdk, rice_yield = terms

      expect(Array(hdk.body).map(&:class)).to eq([Ceradoc::Selagraph::Model::Admonition])
      expect(Array(rice_yield.body).map(&:class)).to eq([Ceradoc::Selagraph::Model::Paragraph])
    end

    it 'round-trips the body through the format model' do
      output = serialize(parse(source))

      expect(output).to include('NOTE: This category includes whole or broken kernels.')
      expect(output).to include('amount of husked rice obtained from paddy')
    end

    it 'carries the body through the hub as typed child nodes' do
      core_terms = to_core(source).children.first.children.grep(Ceradoc::CoreModel::Term)
      hdk, rice_yield = core_terms

      expect(Array(hdk.children).map(&:class)).to eq([Ceradoc::CoreModel::AnnotationBlock])
      expect(Array(rice_yield.children).map(&:class)).to eq([Ceradoc::CoreModel::ParagraphBlock])
    end

    it 'writes the body back after the hub' do
      output = hub(source)

      expect(output).to include('NOTE: This category includes whole or broken kernels.')
      expect(output).to include('amount of husked rice obtained from paddy')
    end
  end

  describe 'the corpus' do
    let(:rice) { File.read(File.expand_path('../fixtures/selagraph/rice.sel', __dir__)) }

    it 'keeps every term body of rice.sel through the hub' do
      output = hub(rice)

      [
        'The starch of waxy rice consists almost entirely of amylopectin.',
        'This category includes whole or broken kernels that are yellow due to alteration.',
        'kernel, whole or broken, which is unripe and/or underdeveloped',
        'amount of husked rice obtained from paddy',
        'It is expressed as a mass fraction of dry product, as a percentage.',
        'See <<figureC-1>>.'
      ].each { |text| expect(output).to include(text) }
    end
  end
end
