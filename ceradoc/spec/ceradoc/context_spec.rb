# frozen_string_literal: true

require 'spec_helper'

module ContextSpecProbe
  # A minimal custom format: enough of FormatModule::Interface to
  # register and parse.
  FORMAT = Module.new do
    extend Ceradoc::FormatModule::Interface

    def self.parse_to_core(text)
      Ceradoc::CoreModel::DocumentElement.new(title: text)
    end

    def self.serialize(_model, **)
      ''
    end
  end
end

# Context enclosure: a Context owns every piece of operating state, so
# two Contexts never see each other's formats, hooks or configuration,
# and the module-level API runs on one default Context per Ractor.
RSpec.describe Ceradoc::Context do
  describe 'on creation' do
    it 'registers every built-in format from its declaration' do
      expect(described_class.new.registered_formats).to include(:asciidoc, :markdown, :html, :cham, :latex)
    end

    it 'carries every format\'s declared lint rules' do
      rules = described_class.new.lint

      expect(rules.rule_ids(:markdown)).to include('MD001')
      expect(rules.rule_ids(:asciidoc)).not_to be_empty
      expect(rules.rule_ids(:include)).to include('INC001')
    end
  end

  describe 'registry operations' do
    subject(:context) { described_class.new }

    it 'detects formats by longest extension match' do
      expect(context.detect_format('foo.adoc')).to eq(:asciidoc)
      expect(context.detect_format('notes.cham.md')).to eq(:cham)
      expect(context.detect_format('foo.unknown')).to be_nil
    end

    it 'reports binary formats' do
      expect(context.binary_format?(:asciidoc)).to be(false)
      expect(context.binary_format?(:docx)).to be(true)
    end

    it 'lists parse/serialize capabilities' do
      expect(context.capabilities[:asciidoc]).to include(parse: true, serialize: true)
      expect(context.serialize_format?(:nonexistent)).to be(false)
    end

    it 'resolves the output format' do
      expect(context.resolve_output_format('out.html')).to eq(:html)
      expect(context.resolve_output_format(nil, default: :markdown)).to eq(:markdown)
    end
  end

  describe 'isolation' do
    let(:context_a) { described_class.new }
    let(:context_b) { described_class.new }

    it 'keeps a custom format out of other contexts' do
      context_a.register_format(:probe, ContextSpecProbe::FORMAT, extensions: ['.probe'])

      expect(context_a.get_format(:probe)).to eq(ContextSpecProbe::FORMAT)
      expect(context_b.get_format(:probe)).to be_nil
      expect(Ceradoc.get_format(:probe)).to be_nil
    end

    it 'keeps hooks per context' do
      context_a.hooks.register(:before_parse) { |content, **| content.sub('Title', 'Context A') }

      expect(context_a.parse('# Title', format: :markdown).title).to eq('Context A')
      expect(context_b.parse('# Title', format: :markdown).title).to eq('Title')
      expect(context_b.hooks.list).to be_empty
    end

    it 'keeps configuration per context' do
      context_a.config.output.default_format = :adoc

      expect(context_b.config.output.default_format).to eq(:html)
    end

    it 'accepts an explicit context in the pipeline' do
      context_a.hooks.register(:before_parse) { |content, **| content.sub('Title', 'Explicit') }

      expect(Ceradoc.parse('# Title', format: :markdown, context: context_a).title).to eq('Explicit')
      expect(Ceradoc.parse('# Title', format: :markdown).title).to eq('Title')
    end
  end

  describe 'the module-level API' do
    it 'runs on one default context per Ractor' do
      expect(Ceradoc.context).to equal(Ceradoc.context)
      expect(Ceradoc.registry).to equal(Ceradoc.context.registry)
      expect(Ceradoc.config).to equal(Ceradoc.context.config)
    end

    it 'routes hooks and configuration setters through that context' do
      Ceradoc::Hooks.register(:before_parse, name: 'default-context-hook') { |content, **| content }
      Ceradoc.configure { |config| config.parser.strict_mode = true }

      expect(Ceradoc.context.hooks.registered?(:before_parse)).to be(true)
      expect(Ceradoc.context.config.parser.strict_mode).to be(true)
    end
  end
end
