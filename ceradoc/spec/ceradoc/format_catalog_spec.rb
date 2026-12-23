# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc'

# FormatCatalog is the static, read-only table of built-in formats; the
# registry operations (get_format, detect_format, ...) live on
# Ceradoc::Context and are covered in context_spec.rb.
RSpec.describe Ceradoc::FormatCatalog do
  describe '.load_format' do
    it 'registers a built-in format into the given context from its declaration' do
      context = Ceradoc::Context.new

      expect(described_class.load_format(:latex, context)).to be(Ceradoc::Latex)
      expect(context.registry.options_for(:latex)[:extensions]).to include('.tex')
    end

    it 'returns nil for unknown, nil or empty format names' do
      context = Ceradoc::Context.new

      expect(described_class.load_format(:nonexistent_format_xyz, context)).to be_nil
      expect(described_class.load_format(nil, context)).to be_nil
      expect(described_class.load_format('', context)).to be_nil
    end

    it 'registers the format under its declared name, not the loader key' do
      context = Ceradoc::Context.new
      described_class.load_format(:htm, context)

      expect(context.registry.registered?(:html)).to be(true)
      expect(context.registry.registered?(:htm)).to be(false)
      expect(context.get_format(:htm)).to be(Ceradoc::Html)
    end
  end

  describe '.load_builtin_formats' do
    it 'registers every built-in format whose module loads' do
      context = Ceradoc::Context.new
      described_class.load_builtin_formats(context)

      expect(context.registered_formats).to include(:asciidoc, :markdown, :html, :cham, :latex)
    end
  end

  describe 'FORMAT_LOADERS' do
    it 'is a frozen table of loader chains' do
      expect(described_class::FORMAT_LOADERS).to be_frozen
      expect(described_class::FORMAT_LOADERS[:asciidoc]).to eq(%i[AsciiDoc])
      expect(described_class::FORMAT_LOADERS[:mirror_json]).to be_frozen
    end
  end
end
