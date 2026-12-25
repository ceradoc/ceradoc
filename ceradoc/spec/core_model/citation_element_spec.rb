# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/reference'

RSpec.describe Ceradoc::CoreModel::CitationElement do
  describe '.new' do
    it 'carries a list of citation keys' do
      element = described_class.new(keys: %w[ISO712 ISO713])

      expect(element.keys).to eq(%w[ISO712 ISO713])
    end

    it 'carries an optional locator, prefix and suffix' do
      element = described_class.new(
        keys: ['ISO712'],
        locator: 'p. 3',
        prefix: 'see',
        suffix: 'and the corrigendum'
      )

      expect(element.locator).to eq('p. 3')
      expect(element.prefix).to eq('see')
      expect(element.suffix).to eq('and the corrigendum')
    end

    it 'leaves the optional parts nil when the citation has none' do
      element = described_class.new(keys: ['ISO712'])

      expect(element.locator).to be_nil
      expect(element.prefix).to be_nil
      expect(element.suffix).to be_nil
    end
  end

  describe 'typing' do
    it 'is an inline element with its own format type' do
      expect(described_class.new(keys: ['a'])).to be_a(Ceradoc::CoreModel::InlineElement)
      expect(described_class.format_type).to eq('citation')
    end

    it 'stays distinct from a cross-reference' do
      expect(described_class.new(keys: ['a'])).not_to be_a(Ceradoc::CoreModel::CrossReferenceElement)
    end

    it 'is reachable from the inline wire-name table' do
      expect(Ceradoc::CoreModel::InlineElement.format_type_class('citation')).to be(described_class)
      expect(Ceradoc::CoreModel::InlineElement::FORMAT_TYPES).to include('citation')
    end

    it 'is registered in the polymorphic wire registry' do
      expect(Ceradoc::CoreModel::TYPE_TO_CLASS['CitationElement']).to eq('Ceradoc::CoreModel::CitationElement')
    end

    it 'declares no link kind, so link rewriting leaves a citation alone' do
      expect(described_class.new(keys: ['a']).link_kind).to be_nil
    end
  end

  describe 'wire round trip' do
    it 'rebuilds through the framework with its keys and locator intact' do
      element = described_class.new(
        keys: %w[ISO712 ISO713],
        locator: 'p. 3',
        prefix: 'see',
        suffix: 'and the corrigendum'
      )

      rebuilt = described_class.from_json(element.to_json)

      expect(rebuilt).to be_a(described_class)
      expect(rebuilt.keys).to eq(%w[ISO712 ISO713])
      expect(rebuilt.locator).to eq('p. 3')
      expect(rebuilt.prefix).to eq('see')
      expect(rebuilt.suffix).to eq('and the corrigendum')
    end

    it 'rebuilds the declared citation edge' do
      element = described_class.new(keys: ['ISO712'], locator: 'p. 3', id: 'c1')

      rebuilt = described_class.from_json(element.to_json)

      expect(rebuilt.edge.kind).to eq('citation')
      expect(rebuilt.edge.address.target).to eq('ISO712')
      expect(rebuilt.edge.address.fragment).to eq('p. 3')
    end
  end

  describe 'declared citation edge' do
    it 'declares a citation edge anchored at the cited key' do
      element = described_class.new(keys: ['ISO712'], id: 'c1')

      expect(element.edges.map(&:kind)).to eq(['citation'])
      expect(element.edge.address.scheme).to eq('anchor')
      expect(element.edge.address.target).to eq('ISO712')
    end

    it 'carries the locator as the address fragment' do
      element = described_class.new(keys: ['ISO712'], locator: 'p. 3')

      expect(element.edge.address.fragment).to eq('p. 3')
    end

    it 'declares no edge when nothing is cited' do
      expect(described_class.new.edges).to eq([])
    end

    it 'agrees with the phase-1 extraction derivation' do
      element = described_class.new(keys: %w[ISO712 ISO713], locator: 'p. 3', id: 'c1')

      expect(Ceradoc::Reference::EdgeSearch.edges_for(element)).to eq(element.edges)
    end
  end

  describe '#semantically_equivalent?' do
    it 'distinguishes citations of different keys' do
      expect(described_class.new(keys: ['a'])).not_to be_semantically_equivalent(described_class.new(keys: ['b']))
    end

    it 'distinguishes citations of different locators' do
      near = described_class.new(keys: ['a'], locator: 'p. 1')
      far = described_class.new(keys: ['a'], locator: 'p. 2')

      expect(near).not_to be_semantically_equivalent(far)
    end

    it 'treats equal citations as equivalent' do
      left = described_class.new(keys: ['a'], locator: 'p. 1')
      right = described_class.new(keys: ['a'], locator: 'p. 1')

      expect(left).to be_semantically_equivalent(right)
    end
  end
end
