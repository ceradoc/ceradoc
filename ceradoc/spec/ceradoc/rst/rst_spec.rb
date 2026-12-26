# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Rst do
  let(:source) { File.read(File.expand_path('../../fixtures/rst/document.rst', __dir__)) }

  describe 'FORMAT_REGISTRATION' do
    it 'declares the name, aliases and extensions' do
      expect(described_class::FORMAT_REGISTRATION).to be_frozen
      expect(described_class::FORMAT_REGISTRATION[:name]).to eq(:rst)
      expect(described_class::FORMAT_REGISTRATION[:aliases]).to eq(%w[rst restructuredtext])
      expect(described_class::FORMAT_REGISTRATION[:extensions]).to eq(['.rst'])
    end

    it 'is loaded by the built-in format catalog' do
      context = Ceradoc::Context.new
      expect(Ceradoc::FormatCatalog.load_format(:rst, context)).to be(described_class)
      expect(context.registry.options_for(:rst)[:extensions]).to include('.rst')
    end

    it 'is registered on the default context under both spellings' do
      expect(Ceradoc.registered_formats).to include(:rst)
      expect(Ceradoc.get_format(:rst)).to be(described_class)
      expect(Ceradoc.normalize_format('restructuredtext')).to eq(:rst)
      expect(Ceradoc.get_format(Ceradoc.normalize_format('restructuredtext'))).to be(described_class)
    end

    it 'detects the format from a .rst filename' do
      expect(Ceradoc.detect_format('guide.rst')).to eq(:rst)
    end
  end

  describe 'the format module contract' do
    it 'parses to CoreModel and serializes back' do
      expect(Ceradoc.parse(source, format: :rst)).to be_a(Ceradoc::CoreModel::DocumentElement)
      expect(Ceradoc.serialize(Ceradoc.parse(source, format: :rst), to: :rst)).to include('Title')
    end

    it 'reports handling only its own model' do
      expect(described_class.handles_model?(described_class.parse(source))).to be(true)
      expect(described_class.handles_model?(Ceradoc::CoreModel::DocumentElement.new)).to be(false)
    end

    it 'lifts a non-own model through Ceradoc.to_core' do
      expect(Ceradoc.to_core(described_class.parse(source))).to be_a(Ceradoc::CoreModel::DocumentElement)
    end

    it 'parses a file' do
      path = File.expand_path('../../fixtures/rst/document.rst', __dir__)
      expect(described_class.parse_file(path)).to be_a(Ceradoc::Rst::Model::Document)
      expect(Ceradoc.parse_file(path, format: :rst)).to be_a(Ceradoc::CoreModel::DocumentElement)
    end
  end

  describe 'hub conversions' do
    it 'converts reStructuredText to AsciiDoc' do
      adoc = Ceradoc.convert(source, from: :rst, to: :asciidoc)
      expect(adoc).to include('= Title')
      expect(adoc).to include('== Section One')
      expect(adoc).to include('* bullet one')
      expect(adoc).to include(':Author: Alice Smith')
    end

    it 'converts AsciiDoc to reStructuredText' do
      rst = Ceradoc.convert("= Doc\n\n== Sec\n\nText *bold*.\n\n* li\n",
                            from: :asciidoc, to: :rst)
      expect(rst).to include("Doc\n=")
      expect(rst).to include("Sec\n-")
      expect(rst).to include('**bold**')
      expect(rst).to include('* li')
    end

    it 'converts Markdown to reStructuredText' do
      rst = Ceradoc.convert("# Doc\n\nSome *em*.\n\n- a\n- b\n", from: :markdown, to: :rst)
      expect(rst).to include("Doc\n=")
      expect(rst).to include('*em*')
      expect(rst).to include("* a\n* b")
    end

    it 'converts reStructuredText to Markdown' do
      md = Ceradoc.convert(source, from: :rst, to: :markdown)
      expect(md).to include('# Title')
      expect(md).to include('- bullet one')
    end

    it 'converts reStructuredText to HTML' do
      html = Ceradoc.convert("Title\n=====\n\nHello *world*.\n", from: :rst, to: :html)
      expect(html).to include('<em>world</em>')
    end
  end

  describe 'the model registry' do
    it 'is frozen and covers every model class' do
      expect(Ceradoc::Rst::Model::Base::TYPE_TO_CLASS).to be_frozen
      expect(Ceradoc::Rst::Model::Base::TYPE_TO_CLASS['Section']).to eq('Ceradoc::Rst::Model::Section')
      expect(Ceradoc::Rst::Model::Base::TYPE_TO_CLASS['GridTable']).to eq('Ceradoc::Rst::Model::GridTable')
    end

    it 'declares no :hash attribute anywhere' do
      offenders = []
      check = lambda do |klass|
        klass.attributes.each do |name, attr|
          offenders << "#{klass}##{name}" if attr.type == :hash
        end
      end
      Ceradoc::Rst::Model.constants.each do |name|
        klass = Ceradoc::Rst::Model.const_get(name)
        check.call(klass) if klass.is_a?(Class) && klass < Ceradoc::Rst::Model::Base
      end
      expect(offenders).to be_empty
    end

    it 'declares no hand-rolled serialization method' do
      forbidden = %i[to_h to_hash from_h from_hash to_json from_json serialize serialize_content]
      offenders = []
      Ceradoc::Rst::Model.constants.each do |name|
        klass = Ceradoc::Rst::Model.const_get(name)
        next unless klass.is_a?(Class) && klass < Ceradoc::Rst::Model::Base

        offenders.concat(klass.instance_methods(false) & forbidden)
      end
      expect(offenders).to be_empty
    end
  end
end

RSpec.describe Ceradoc::Rst::Transform::Correspondence do
  it 'loads RST correspondence hooks for both dispatch directions' do
    expect(described_class.to_core(Ceradoc::Rst::Model::Paragraph)).to eq(:convert_paragraph)
    expect(described_class.to_core(Ceradoc::Rst::Model::CitationReference))
      .to eq(:convert_citation_reference)
    expect(described_class.from_core(Ceradoc::CoreModel::ParagraphBlock)).to eq(:convert_paragraph)
    expect(described_class.from_core(Ceradoc::CoreModel::CitationElement))
      .to eq(:convert_inline_element)
  end

  it 'walks class ancestors so an unlisted subclass inherits its parent hook' do
    expect(described_class.to_core(Ceradoc::Rst::Model::GridTable)).to eq(:convert_table)
    expect(described_class.to_core(Ceradoc::Rst::Model::SimpleTable)).to eq(:convert_table)
    expect(described_class.from_core(Ceradoc::CoreModel::PreambleElement))
      .to eq(:convert_structural_element)
  end

  it 'lets a subclass entry win over its parent hook' do
    expect(described_class.from_core(Ceradoc::CoreModel::SectionElement)).to eq(:convert_section)
    expect(described_class.from_core(Ceradoc::CoreModel::BoldElement)).to eq(:convert_bold)
  end

  it 'reports no hook for a class the table does not cover' do
    expect(described_class.to_core(Ceradoc::Rst::Model::Base)).to be_nil
    expect(described_class.from_core(Ceradoc::CoreModel::FrontmatterBlock)).to be_nil
  end

  it 'keeps the loaded table frozen' do
    expect(described_class.table).to be_frozen
  end

  it 'names a public hook the transformer implements for every declared pair' do
    {
      'to_core_model' => Ceradoc::Rst::Transform::ToCoreModel,
      'from_core_model' => Ceradoc::Rst::Transform::FromCoreModel
    }.each do |direction, transformer|
      pairs = described_class.table.fetch(direction)
      expect(pairs).not_to be_empty
      pairs.each_value do |entry|
        hook = entry.fetch('hook').to_sym
        expect(transformer.public_instance_methods).to include(hook),
                                                       "#{direction} names a missing #{hook}"
      end
    end
  end
end
