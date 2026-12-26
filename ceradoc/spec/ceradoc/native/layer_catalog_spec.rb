# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc'
require 'json'

# LayerCatalog is the static, read-only table of materialization layers
# (#610). Each format declares its own layer in a frozen
# NATIVE_LAYER_REGISTRATION; Ceradoc::Native::Materializer resolves a layer
# by name and knows nothing else about any format.
RSpec.describe Ceradoc::Native::LayerCatalog do
  describe '.fetch' do
    it 'resolves each built-in layer from its own declaration' do
      expect(described_class.fetch(:adoc).root).to be(Ceradoc::AsciiDoc::Model::Document)
      expect(described_class.fetch(:md).root).to be(Ceradoc::Markdown::Document)
      expect(described_class.fetch(:core).root).to be(Ceradoc::CoreModel::DocumentElement)
      expect(described_class.fetch(:latex).root).to be(Ceradoc::Latex::Model::Document)
      expect(described_class.fetch(:selagraph).root).to be(Ceradoc::Selagraph::Model::Document)
      expect(described_class.fetch(:rst).root).to be(Ceradoc::Rst::Model::Document)
    end

    it 'resolves a layer by String or Symbol and memoizes the Layer' do
      expect(described_class.fetch('adoc')).to equal(described_class.fetch(:adoc))
    end

    it 'reads the wire discriminator and node table the format declared' do
      adoc = described_class.fetch(:adoc)
      core = described_class.fetch(:core)

      expect(adoc.discriminator).to eq('model')
      expect(adoc.nodes).to equal(Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS)
      expect(core.discriminator).to eq('type')
      expect(core.nodes).to equal(Ceradoc::CoreModel::TYPE_TO_CLASS)
    end

    it 'raises ArgumentError for an undeclared layer' do
      expect { described_class.fetch(:no_such_layer) }
        .to raise_error(ArgumentError, /unknown materializer layer :no_such_layer/)
    end
  end

  describe 'the declared hook contract' do
    it 'carries no hook for a format that needs no post-load fixup' do
      md = described_class.fetch(:md)
      model = Object.new

      expect(md.normalizers).to eq([Ceradoc::Markdown::NativeLayer])
      expect(md.restorers).to be_empty
      expect(md.restore(model, nil)).to equal(model)
    end

    it 'runs a format normalizer over the raw wire' do
      md = described_class.fetch(:md)
      raw = { 'model' => 'Paragraph', 'children' => ['run'] }

      expect(md.normalize(raw)).to eq(
        'model' => 'Paragraph',
        'children' => [{ 'model' => 'Text', 'attributes' => [], 'content' => 'run' }]
      )
    end

    it 'leaves the wire untouched when a format declares no normalizer' do
      layer = Ceradoc::Native::Layer.new(
        name: :bare, root: 'Ceradoc::CoreModel::DocumentElement', discriminator: 'type'
      )
      raw = { 'type' => 'ParagraphBlock', 'children' => ['run'] }

      expect(layer.normalize(raw)).to equal(raw)
    end
  end

  describe '.register / .unregister' do
    after do
      described_class.unregister(:probe_layer)
      described_class.unregister(:adoc)
    end

    it 'adds a layer this Ractor can materialize, built from the same shape' do
      layer = described_class.register(
        :probe_layer,
        root: 'Ceradoc::CoreModel::DocumentElement',
        discriminator: 'type',
        nodes: 'Ceradoc::CoreModel::TYPE_TO_CLASS'
      )

      expect(described_class.fetch(:probe_layer)).to equal(layer)
      expect(described_class.fetch(:probe_layer).node_class('type' => 'ParagraphBlock'))
        .to be(Ceradoc::CoreModel::ParagraphBlock)
      expect(described_class.registered_layers).to include(:probe_layer.to_s)
    end

    it 'overrides a built-in layer for this Ractor only' do
      built_in = described_class.fetch(:adoc)
      replacement = described_class.register(
        :adoc, root: 'Ceradoc::CoreModel::DocumentElement', discriminator: 'type'
      )

      expect(described_class.fetch(:adoc)).to equal(replacement)
      described_class.unregister(:adoc)
      expect(described_class.fetch(:adoc)).to equal(built_in)
    end
  end

  describe 'LAYER_LOADERS' do
    it 'is a frozen table of loader chains' do
      expect(described_class::LAYER_LOADERS).to be_frozen
      expect(described_class::LAYER_LOADERS[:adoc]).to eq(%i[AsciiDoc])
    end

    it 'names every built-in layer a format declares' do
      declared = %w[
        Ceradoc::AsciiDoc Ceradoc::Markdown Ceradoc::CoreModel
        Ceradoc::Latex Ceradoc::Selagraph Ceradoc::Rst
      ]
      loaders = described_class::LAYER_LOADERS.values.map { |chain| "Ceradoc::#{chain.join('::')}" }

      expect(loaders).to match_array(declared)
    end
  end

  describe 'BUILTIN' do
    it 'is published frozen and shareable for worker Ractors' do
      expect(described_class::BUILTIN).to be_frozen
      expect(Ractor.shareable?(described_class::BUILTIN)).to be(true)
      expect(Ractor.shareable?(described_class::BUILTIN['adoc'])).to be(true)
    end
  end
end

RSpec.describe Ceradoc::Native::Layer do
  it 'is frozen, with every member shareable read-only content' do
    layer = Ceradoc::Native::LayerCatalog.fetch(:core)

    expect(layer).to be_frozen
    expect(Ractor.shareable?(layer)).to be(true)
    expect(layer.name).to be_frozen
  end

  it 'resolves the constants a declaration names' do
    layer = described_class.new(
      name: :probe,
      root: 'Ceradoc::Markdown::Document',
      discriminator: 'model',
      nodes: 'Ceradoc::Markdown::Serialization::TYPE_TO_CLASS',
      normalizers: [Ceradoc::Markdown::NativeLayer]
    )

    expect(layer.root).to be(Ceradoc::Markdown::Document)
    expect(layer.normalizers).to eq([Ceradoc::Markdown::NativeLayer])
  end

  describe '#node_class' do
    subject(:node_class) { Ceradoc::Native::LayerCatalog.fetch(layer).node_class(raw) }

    let(:layer) { :adoc }

    context 'when the wire names a known node' do
      let(:raw) { { 'model' => 'Table' } }

      it('is that model class') { is_expected.to be(Ceradoc::AsciiDoc::Model::Table) }
    end

    context 'when the wire carries no discriminator' do
      let(:raw) { { 'content' => 'x' } }

      it('is nil') { is_expected.to be_nil }
    end

    context 'when the wire names no known node' do
      let(:raw) { { 'model' => 'NoSuchModel' } }

      it('is nil') { is_expected.to be_nil }
    end

    context 'when the payload is not a hash' do
      let(:raw) { 'x' }

      it('is nil') { is_expected.to be_nil }
    end
  end

  describe '#root_class' do
    it 'falls back to the layer document root' do
      layer = Ceradoc::Native::LayerCatalog.fetch(:md)

      expect(layer.root_class({ 'model' => 'Paragraph' })).to be(Ceradoc::Markdown::Paragraph)
      expect(layer.root_class({})).to be(Ceradoc::Markdown::Document)
    end
  end
end

# The materializer itself: every format-specific fixup now runs through the
# layer a format declared, so these end-to-end cases are what prove the
# declared hooks replaced the branches that used to live here.
RSpec.describe Ceradoc::Native::Materializer do
  def materialize(layer, wire)
    described_class.from_json(layer, JSON.generate(wire))
  end

  it 'wraps bare Markdown text runs as Text records before lutaml loads' do
    block = materialize(:md, 'model' => 'Paragraph', 'children' => ['a run'])

    expect(block).to be_a(Ceradoc::Markdown::Paragraph)
    expect(block.children.first).to be_a(Ceradoc::Markdown::Text)
    expect(block.children.first.content).to eq('a run')
  end

  it 'wraps plain AsciiDoc table-cell runs and restores the literal strings' do
    cell = materialize(:adoc, 'model' => 'TableCell', 'content' => ['plain run'])

    expect(cell).to be_a(Ceradoc::AsciiDoc::Model::TableCell)
    expect(cell.content).to eq(['plain run'])
  end

  it 'rebuilds CoreModel DefinitionItem children from the rich wire' do
    item = materialize(
      :core,
      'type' => 'DefinitionItem', 'term' => 'T',
      'term_children' => ['term text', { 'type' => 'TextContent', 'text' => 'term node' }],
      'definition_children' => [{ 'type' => 'TextContent', 'text' => 'definition node' }]
    )

    expect(item).to be_a(Ceradoc::CoreModel::DefinitionItem)
    expect(item.term_children).to eq(['term text', Ceradoc::CoreModel::TextContent.new(text: 'term node')])
    expect(item.definition_children).to eq([Ceradoc::CoreModel::TextContent.new(text: 'definition node')])
  end

  it 'marks attributes the wire omitted as using their default' do
    block = materialize(:md, 'model' => 'Paragraph', 'children' => [])

    expect(block.using_default?(:text)).to be(true)
    expect(block.using_default?(:children)).to be(false)
  end

  it 'refuses an undeclared layer' do
    expect { materialize(:no_such_layer, 'model' => 'Paragraph') }
      .to raise_error(ArgumentError, /unknown materializer layer :no_such_layer/)
  end
end
