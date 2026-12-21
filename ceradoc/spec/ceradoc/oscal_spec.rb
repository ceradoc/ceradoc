# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'yaml'

RSpec.describe Ceradoc::Oscal do
  let(:source) do
    <<~ADOC
      = Test Catalog
      :published: '2024-01-02T03:04:05Z'
      :last-modified: '2024-01-02T03:04:05Z'
      :version: '1.0'
      :oscal-version: 1.0.0
      :remarks: Test remarks

      [[group_1]]
      == Access Control

      [[control_1]]
      === Policy

      Clause:: 5.1
      Type:: Preventive

      [[part_control]]
      ==== Control

      Establish the policy.

      [[part_guidance]]
      ==== Guidance

      Review the policy regularly.

      * First item
      * Second item
    ADOC
  end

  let(:core) { Ceradoc.parse(source, format: :asciidoc) }

  describe 'format registration' do
    it 'is registered as a serializable output format' do
      expect(Ceradoc.registered_formats).to include(:oscal)
      expect(Ceradoc.serialize_format?(:oscal)).to be true
    end

    it 'detects OSCAL output file extensions' do
      expect(Ceradoc.detect_format('catalog.oscal.yaml')).to eq(:oscal)
      expect(Ceradoc.detect_format('catalog.oscal.json')).to eq(:oscal)
    end

    it 'rejects parsing from OSCAL' do
      expect { Ceradoc.parse('catalog: {}', format: :oscal) }
        .to raise_error(Ceradoc::UnsupportedFormatError)
    end
  end

  describe '.serialize' do
    it 'projects CoreModel sections to OSCAL groups, controls, and parts' do
      output = Ceradoc.serialize(core, to: :oscal)
      catalog = YAML.safe_load(output).fetch('catalog')

      expect(catalog['uuid']).to match(/\A[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/)
      expect(catalog['metadata']).to include(
        'title' => 'Test Catalog',
        'published' => '2024-01-02T03:04:05Z',
        'last-modified' => '2024-01-02T03:04:05Z',
        'version' => '1.0',
        'oscal-version' => '1.0.0',
        'remarks' => 'Test remarks'
      )

      group = catalog['groups'].first
      expect(group).to include('id' => 'group_1', 'title' => 'Access Control')

      control = group['controls'].first
      expect(control).to include('id' => 'control_1', 'title' => 'Policy')
      expect(control['props']).to eq(
        [
          { 'name' => 'clause', 'value' => '5.1' },
          { 'name' => 'type', 'value' => 'Preventive' }
        ]
      )
      expect(control['parts'].map { |part| part['id'] }).to eq(%w[part_control part_guidance])

      control_part, guidance_part = control['parts']
      expect(control_part).to include(
        'id' => 'part_control',
        'name' => 'Control',
        'prose' => 'Establish the policy.'
      )
      expect(guidance_part).to include('id' => 'part_guidance', 'name' => 'Guidance')
      expect(guidance_part['prose']).to include('Review the policy regularly.')
      expect(guidance_part['prose']).to include('First item')
    end

    it 'uses a caller-supplied UUID' do
      uuid = '11111111-1111-5111-8111-111111111111'
      output = Ceradoc.serialize(core, to: :oscal, uuid: uuid)
      catalog = YAML.safe_load(output).fetch('catalog')

      expect(catalog['uuid']).to eq(uuid)
    end

    it 'produces valid JSON output' do
      json = Ceradoc.serialize(core, to: :oscal, format: :json, pretty: false)
      catalog = JSON.parse(json).fetch('catalog')

      expect(catalog['groups'].first['controls'].first['id']).to eq('control_1')
    end

    it 'produces XML output' do
      xml = Ceradoc.serialize(core, to: :oscal, format: :xml)

      expect(xml).to include('<catalog')
      expect(xml).to include('<group id="group_1">')
      expect(xml).to include('<control id="control_1"')
    end

    it 'rejects an unknown output format' do
      expect { Ceradoc.serialize(core, to: :oscal, format: :toml) }
        .to raise_error(ArgumentError, /Unsupported OSCAL output format/)
    end
  end

  describe '.convert' do
    it 'converts AsciiDoc directly to an OSCAL catalog' do
      catalog = YAML.safe_load(Ceradoc.convert(source, from: :asciidoc, to: :oscal)).fetch('catalog')

      expect(catalog['groups'].first['controls'].first['parts'].size).to eq(2)
    end
  end

  describe '.to_catalog' do
    it 'returns the typed OSCAL catalog model' do
      catalog = described_class.to_catalog(core)

      expect(catalog).to be_a(Ceradoc::Oscal::Catalog)
      expect(catalog.metadata).to be_a(Ceradoc::Oscal::Metadata)
      expect(catalog.groups.first).to be_a(Ceradoc::Oscal::Group)
      expect(catalog.groups.first.controls.first).to be_a(Ceradoc::Oscal::Control)
      expect(catalog.groups.first.controls.first.parts.first).to be_a(Ceradoc::Oscal::Part)
    end
  end

  describe '.to_oscal' do
    it 'returns the catalog projection hash' do
      oscal = described_class.to_oscal(core)

      expect(oscal['metadata']['oscal-version']).to eq('1.0.0')
      expect(oscal['groups'].first['controls'].first['id']).to eq('control_1')
    end
  end

  describe Ceradoc::Oscal::Transform::Correspondence do
    it 'loads OSCAL correspondence hooks for CoreModel classes' do
      expect(described_class.from_core(Ceradoc::CoreModel::DocumentElement)).to eq(:project_document)
      expect(described_class.from_core(Ceradoc::CoreModel::ParagraphBlock)).to eq(:project_block)
      expect(described_class.from_core(Ceradoc::CoreModel::ListBlock)).to eq(:project_list_block)
    end
  end
end
