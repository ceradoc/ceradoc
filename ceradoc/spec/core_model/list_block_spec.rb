# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::CoreModel::ListBlock do
  describe '.new' do
    let(:first_item) { Ceradoc::CoreModel::ListItem.new(marker: '*', content: 'First') }
    let(:second_item) { Ceradoc::CoreModel::ListItem.new(marker: '*', content: 'Second') }

    it 'creates an unordered list with items' do
      list = described_class.new(
        marker_type: 'asterisk',
        marker_level: 1,
        items: [first_item, second_item]
      )

      expect(list.marker_type).to eq('asterisk')
      expect(list.marker_level).to eq(1)
      expect(list.items).to be_an(Array)
      expect(list.items.count).to eq(2)
    end

    it 'defaults marker_level to 1' do
      list = described_class.new(marker_type: 'asterisk', items: [])

      expect(list.marker_level).to eq(1)
    end
  end

  describe '#semantically_equivalent?' do
    let(:item) { Ceradoc::CoreModel::ListItem.new(marker: '*', content: 'Item') }
    let(:list) { described_class.new(marker_type: 'asterisk', marker_level: 1, items: [item]) }
    let(:deeper_list) { described_class.new(marker_type: 'asterisk', marker_level: 2, items: [item]) }
    let(:numbered_list) { described_class.new(marker_type: 'numbered', marker_level: 1, items: [item]) }

    it 'returns true for lists with same marker type and items' do
      # Different marker_level shouldn't affect equivalence
      expect(list.semantically_equivalent?(deeper_list)).to be true
    end

    it 'returns false for lists with different marker types' do
      expect(list.semantically_equivalent?(numbered_list)).to be false
    end
  end

  describe 'inheritance' do
    it 'inherits from CoreModel::Base' do
      expect(described_class.superclass).to eq(Ceradoc::CoreModel::Base)
    end
  end
end

RSpec.describe Ceradoc::CoreModel::ListItem do
  describe '.new' do
    it 'creates a simple list item' do
      item = described_class.new(marker: '*', content: 'Item text')

      expect(item.marker).to eq('*')
      expect(item.content).to eq('Item text')
    end

    it 'creates a list item with nested list' do
      nested_list = Ceradoc::CoreModel::ListBlock.new(
        marker_type: 'asterisk',
        marker_level: 2,
        items: []
      )
      item = described_class.new(
        marker: '*',
        content: 'Parent',
        nested_list: nested_list
      )

      expect(item.nested_list).to be_a(Ceradoc::CoreModel::ListBlock)
      expect(item.nested_list.marker_level).to eq(2)
    end
  end

  describe '#semantically_equivalent?' do
    let(:item) { described_class.new(marker: '*', content: 'Item') }
    let(:duplicate) { described_class.new(marker: '*', content: 'Item') }
    let(:dash_marker_item) { described_class.new(marker: '-', content: 'Item') } # Different marker
    let(:different_content) { described_class.new(marker: '*', content: 'Different') } # Different content

    it 'returns true for items with same content' do
      expect(item.semantically_equivalent?(duplicate)).to be true
    end

    it "returns true for items with different markers (marker doesn't affect semantics)" do
      expect(item.semantically_equivalent?(dash_marker_item)).to be true
    end

    it 'returns false for items with different content' do
      expect(item.semantically_equivalent?(different_content)).to be false
    end
  end

  describe 'inheritance' do
    it 'inherits from CoreModel::Base' do
      expect(described_class.superclass).to eq(Ceradoc::CoreModel::Base)
    end
  end
end
