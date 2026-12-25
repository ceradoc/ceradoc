# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::AsciiDoc::Model::DocumentAttributes do
  describe '.new' do
    it 'creates empty document attributes' do
      attrs = described_class.new

      expect(attrs.data).to be_nil.or be_empty
    end

    it 'creates document attributes with data' do
      attr1 = Ceradoc::AsciiDoc::Model::Attribute.new(key: 'author', value: 'John Doe')
      attr2 = Ceradoc::AsciiDoc::Model::Attribute.new(key: 'version', value: '1.0')
      attrs = described_class.new(data: [attr1, attr2])

      expect(attrs.data).to contain_exactly(attr1, attr2)
    end
  end

  describe '#data' do
    it 'can be assigned' do
      attrs = described_class.new
      attr = Ceradoc::AsciiDoc::Model::Attribute.new(key: 'title', value: 'My Document')
      attrs.data = [attr]

      expect(attrs.data).to include(attr)
    end
  end

  describe '#to_hash' do
    it 'emits the declared key_value mapping, not a flat key/value projection' do
      attrs = described_class.new
      attrs.data = [
        Ceradoc::AsciiDoc::Model::Attribute.new(key: 'author', value: 'Jane Doe'),
        Ceradoc::AsciiDoc::Model::Attribute.new(key: 'email', value: 'jane@example.com')
      ]

      expect(attrs.to_hash).to eq(
        'model' => 'DocumentAttributes',
        'data' => [
          { 'model' => 'Attribute', 'key' => 'author', 'value' => 'Jane Doe', 'line_break' => "\n" },
          { 'model' => 'Attribute', 'key' => 'email', 'value' => 'jane@example.com', 'line_break' => "\n" }
        ]
      )
    end

    it 'round-trips through the mapping' do
      attrs = described_class.new
      attrs.data = [Ceradoc::AsciiDoc::Model::Attribute.new(key: 'author', value: 'Jane Doe')]

      expect(described_class.from_hash(attrs.to_hash)).to eq(attrs)
      expect(described_class.from_hash(attrs.to_hash).get_attribute('author')).to eq('Jane Doe')
    end

    it 'round-trips an empty container' do
      attrs = described_class.new

      expect(described_class.from_hash(attrs.to_hash).get_attribute('author')).to be_nil
    end
  end

  describe '#get_attribute' do
    it 'returns attribute value by name' do
      attrs = described_class.new
      attrs.data = [Ceradoc::AsciiDoc::Model::Attribute.new(key: 'version', value: '2.0')]

      expect(attrs.get_attribute('version')).to eq('2.0')
    end

    it 'returns nil for non-existent attribute' do
      attrs = described_class.new

      expect(attrs.get_attribute('nonexistent')).to be_nil
    end

    it 'finds attribute by symbol name' do
      attrs = described_class.new
      attrs.data = [Ceradoc::AsciiDoc::Model::Attribute.new(key: 'title', value: 'Test')]

      expect(attrs.get_attribute(:title)).to eq('Test')
    end

    it 'handles nil data gracefully' do
      attrs = described_class.new
      attrs.data = nil

      expect(attrs.get_attribute('any')).to be_nil
    end
  end

  describe 'inheritance' do
    it 'inherits from Ceradoc::AsciiDoc::Model::Base' do
      attrs = described_class.new

      expect(attrs).to be_a(Ceradoc::AsciiDoc::Model::Base)
    end
  end
end
