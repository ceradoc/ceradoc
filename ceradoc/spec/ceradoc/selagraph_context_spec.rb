# frozen_string_literal: true

require 'spec_helper'

# Selagraph contexts (#630 layer 4): an explicit, immutable context stack —
# document → module → section → block → annotation. `this` is the node of the
# innermost frame; name resolution is lexical, innermost frame outward, and
# never dynamic.
RSpec.describe Ceradoc::Selagraph::Context do
  def first_block(source, klass)
    Ceradoc::Selagraph::Tree.collect(Ceradoc::Selagraph.parse(source), klass).first
  end

  let(:document) { Ceradoc::Selagraph.parse(source) }
  let(:source) { "~~ Scope\n\nBody.\n" }
  let(:section) { Ceradoc::Selagraph::Tree.collect(document, Ceradoc::Selagraph::Model::Section).first }
  let(:paragraph) { Ceradoc::Selagraph::Tree.collect(document, Ceradoc::Selagraph::Model::Paragraph).first }
  let(:root) { described_class.for_document(document) }

  describe 'the frame stack' do
    it 'opens on the document frame' do
      expect(root.kinds).to eq([:document])
      expect(root.depth).to eq(1)
      expect(root.this).to equal(document)
    end

    it 'derives the frame kind from the node it is pushed for' do
      module_declaration = first_block("module m {\n  type clause {}\n}\n",
                                       Ceradoc::Selagraph::Model::ModuleDeclaration)
      review = first_block("review(name: ISO) {\nA note.\n}\n",
                           Ceradoc::Selagraph::Model::ReviewAnnotation)

      expect(described_class.kind_of(document)).to eq(:document)
      expect(described_class.kind_of(module_declaration)).to eq(:module)
      expect(described_class.kind_of(section)).to eq(:section)
      expect(described_class.kind_of(paragraph)).to eq(:block)
      expect(described_class.kind_of(review)).to eq(:annotation)
    end

    it 'walks document → module → section → block → annotation' do
      module_declaration = first_block("module m {\n  type clause {}\n}\n",
                                       Ceradoc::Selagraph::Model::ModuleDeclaration)
      review = first_block("review(name: ISO) {\nA note.\n}\n",
                           Ceradoc::Selagraph::Model::ReviewAnnotation)
      context = root.push(module_declaration).push(section).push(paragraph).push(review)

      expect(context.kinds).to eq(%i[document module section block annotation])
      expect(context.depth).to eq(5)
    end
  end

  describe 'the axes' do
    it 'answers `this` with the innermost node' do
      context = root.push(section).push(paragraph)

      expect(context.this).to equal(paragraph)
    end

    it 'answers `parent` with the node outside the innermost frame' do
      context = root.push(section).push(paragraph)

      expect(context.parent).to equal(section)
    end

    it 'answers `doc` with the document at the bottom of the stack' do
      context = root.push(section).push(paragraph)

      expect(context.doc).to equal(document)
    end

    it 'has no parent on the document frame' do
      expect(root.parent).to be_nil
    end

    it 'answers `this` with the document on the document frame' do
      expect(root.this).to equal(document)
    end
  end

  describe 'immutability' do
    it 'is frozen' do
      expect(root).to be_frozen
      expect(root.frames).to be_frozen
      expect(root.frames.first).to be_frozen
    end

    it 'returns a new context from push and leaves the original untouched' do
      pushed = root.push(section)

      expect(pushed).not_to equal(root)
      expect(pushed.kinds).to eq(%i[document section])
      expect(root.kinds).to eq([:document])
    end

    it 'returns a new context from bind and leaves the original untouched' do
      bound = root.bind('title', Ceradoc::Selagraph::Value.scalar('Scope'))

      expect(bound).not_to equal(root)
      expect(bound.lookup('title')).to eq(Ceradoc::Selagraph::Value.scalar('Scope'))
      expect(root.lookup('title')).to be_nil
    end

    it 'shares the frames it did not change' do
      pushed = root.push(section)

      expect(pushed.frames.first).to equal(root.frames.first)
    end
  end

  describe 'lexical name resolution' do
    let(:inner_value) { Ceradoc::Selagraph::Value.scalar('inner') }
    let(:outer_value) { Ceradoc::Selagraph::Value.scalar('outer') }

    it 'resolves a binding from the frame it was bound on' do
      context = root.bind('title', outer_value)

      expect(context.lookup('title')).to eq(outer_value)
      expect(context.bound?('title')).to be(true)
    end

    it 'sees an outer binding from an inner frame' do
      context = root.bind('title', outer_value).push(section).push(paragraph)

      expect(context.lookup('title')).to eq(outer_value)
    end

    it 'lets an inner binding shadow an outer one' do
      context = root.bind('title', outer_value).push(section).bind('title', inner_value)

      expect(context.lookup('title')).to eq(inner_value)
      expect(context.parent_context.lookup('title')).to eq(outer_value)
    end

    it 'returns nil for a name no frame binds' do
      expect(root.lookup('nowhere')).to be_nil
      expect(root.bound?('nowhere')).to be(false)
    end

    it 'carries a module scope as a frame' do
      module_declaration = first_block("module m {\n  type clause {}\n}\n",
                                       Ceradoc::Selagraph::Model::ModuleDeclaration)
      context = root.push_module(module_declaration, 'clause' => Ceradoc::Selagraph::Value.scalar('m.clause'))
                    .push(section)

      expect(context.kinds).to eq(%i[document module section])
      expect(context.lookup('clause')).to eq(Ceradoc::Selagraph::Value.scalar('m.clause'))
    end
  end
end
