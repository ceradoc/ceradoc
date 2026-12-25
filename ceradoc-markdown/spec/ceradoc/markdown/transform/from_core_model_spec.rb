# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Markdown::Transform::FromCoreModel do
  # The Markdown model declares DefinitionTerm#text_children and
  # DefinitionItem#inline_content as Ceradoc::Markdown::Base collections.
  # The CoreModel side carries mixed String + InlineElement children
  # (CoreModel::DefinitionItem#term_children / #definition_children), and
  # the engine returns a plain text run as a bare String, so the transform
  # is where the bare strings must become typed nodes (#610).
  describe '.transform' do
    let(:adoc_source) do
      <<~ADOC
        term with **bold**::
          definition with `code`
      ADOC
    end

    let(:core_model) { Ceradoc.parse(adoc_source, format: :asciidoc) }
    let(:md_model) { described_class.transform(core_model) }

    def definition_terms(node, out = [], seen = {}.compare_by_identity)
      return out unless node.is_a?(Lutaml::Model::Serializable)
      return out if seen[node]

      seen[node] = true
      out << node if node.is_a?(Ceradoc::Markdown::DefinitionTerm)
      node.class.attributes.each_key do |name|
        value = node.public_send(name)
        Array(value).each { |item| definition_terms(item, out, seen) }
      end
      out
    end

    it 'types every term child as a Markdown model, with no bare String' do
      terms = definition_terms(md_model)

      expect(terms).not_to be_empty
      terms.each do |term|
        expect(term.text_children).not_to be_empty
        expect(term.text_children).to all(be_a(Ceradoc::Markdown::Base))
      end
    end

    it 'types every definition child as a Markdown model, with no bare String' do
      definitions = definition_terms(md_model).flat_map(&:definitions)

      expect(definitions).not_to be_empty
      definitions.each do |definition|
        expect(definition.inline_content).not_to be_empty
        expect(definition.inline_content).to all(be_a(Ceradoc::Markdown::Base))
      end
    end

    it 'keeps the plain text runs as Markdown::Text' do
      text_nodes = definition_terms(md_model).flat_map(&:text_children)
                                             .select { |child| child.is_a?(Ceradoc::Markdown::Text) }

      expect(text_nodes.map(&:content)).to include('term with ')
    end

    it 'keeps the inline formatting nodes' do
      classes = definition_terms(md_model).flat_map(&:text_children).map(&:class)

      expect(classes).to include(Ceradoc::Markdown::Strong)
    end

    it 'serializes the transformed model, keeping the inline formatting' do
      # Before the children were typed this raised
      # Lutaml::Model::IncorrectModelError on to_json.
      expect(Ceradoc.serialize(md_model, to: :markdown)).to eq(
        "term with **bold**\n: definition with `code`"
      )
    end

    it 'round-trips the transformed model through the data lane' do
      reloaded = Ceradoc::Markdown::Document.from_json(md_model.to_json)

      expect(reloaded).to eq(md_model)
    end
  end
end
