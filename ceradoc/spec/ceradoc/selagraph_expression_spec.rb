# frozen_string_literal: true

require 'spec_helper'

# Selagraph expressions (#630 layer 3) and introspection (#630 layer 5):
# `{ … }` is a real expression — path steps, axes, predicates, comparisons,
# comprehensions — evaluated against a context, with a result algebra of
# node | list | scalar; the built-in queries read the document's own model.
RSpec.describe Ceradoc::Selagraph::Expression do
  let(:parser) { described_class::Parser }

  describe 'the expression parser' do
    it 'parses a dotted path into steps' do
      expression = parser.parse('a.b.c')

      expect(expression).to be_a(Ceradoc::Selagraph::Model::PathExpression)
      expect(expression.steps.map(&:name)).to eq(%w[a b c])
    end

    it 'parses a predicate attached to a step' do
      expression = parser.parse('sections[type ~= "*.clause"]')
      step = expression.steps.first
      predicate = step.predicates.first

      expect(expression.steps.size).to eq(1)
      expect(step.name).to eq('sections')
      expect(predicate).to be_a(Ceradoc::Selagraph::Model::BinaryExpression)
      expect(predicate.operator).to eq('~=')
      expect(predicate.left.root_name).to eq('type')
      expect(predicate.right).to be_a(Ceradoc::Selagraph::Model::LiteralExpression)
      expect(predicate.right.value).to eq('*.clause')
      expect(predicate.right.literal_type).to eq('string')
    end

    it 'parses a call' do
      expression = parser.parse('count(sections)')

      expect(expression).to be_a(Ceradoc::Selagraph::Model::CallExpression)
      expect(expression.name).to eq('count')
      expect(expression.arguments.size).to eq(1)
      expect(expression.arguments.first).to be_a(Ceradoc::Selagraph::Model::PathExpression)
    end

    it 'parses a dotted call' do
      expression = parser.parse('model.describe("iso-standard.clause")')

      expect(expression).to be_a(Ceradoc::Selagraph::Model::CallExpression)
      expect(expression.name).to eq('model.describe')
      expect(expression.arguments.first.value).to eq('iso-standard.clause')
    end

    it 'parses literals by type' do
      expect(parser.parse('"text"').literal_type).to eq('string')
      expect(parser.parse('42').literal_type).to eq('integer')
      expect(parser.parse('42').value).to eq('42')
      expect(parser.parse('true').literal_type).to eq('boolean')
      expect(parser.parse('nil').literal_type).to eq('nil')
    end

    it 'parses a comprehension' do
      expression = parser.parse(
        'for s in sections where type ~= "*.clause" { entry(s.title, s.id) }'
      )

      expect(expression).to be_a(Ceradoc::Selagraph::Model::ForExpression)
      expect(expression.variable).to eq('s')
      expect(expression.source).to be_a(Ceradoc::Selagraph::Model::PathExpression)
      expect(expression.where.operator).to eq('~=')
      expect(expression.body.size).to eq(1)
      expect(expression.body.first.name).to eq('entry')
      expect(expression.body.first.arguments.map(&:root_name)).to eq(%w[s s])
    end

    it 'parses `not` and boolean operators' do
      expression = parser.parse('not count(sections) == 0 and true')

      expect(expression).to be_a(Ceradoc::Selagraph::Model::BinaryExpression)
      expect(expression.operator).to eq('and')
      expect(expression.left).to be_a(Ceradoc::Selagraph::Model::UnaryExpression)
    end

    it 'returns nil for an empty expression' do
      expect(parser.parse('')).to be_nil
      expect(parser.parse('   ')).to be_nil
    end

    it 'raises ParseError for text it cannot read' do
      expect { parser.parse('sections[') }.to raise_error(described_class::ParseError)
      expect { parser.parse('count(') }.to raise_error(described_class::ParseError)
      expect { parser.parse('this..bad') }.to raise_error(described_class::ParseError)
      expect { parser.parse('"unterminated') }.to raise_error(described_class::ParseError)
    end
  end

  describe 'the expression display' do
    def round_trip(text)
      expression = parser.parse(text)
      described_class::Display.render(expression)
    end

    it 'renders the canonical source text' do
      expect(round_trip('sections[type ~= "*.clause"]')).to eq('sections[type ~= "*.clause"]')
      expect(round_trip('count(sections[type ~= "*.clause"]) > 0'))
        .to eq('count(sections[type ~= "*.clause"]) > 0')
      expect(round_trip('for s in sections where type ~= "*.clause" { entry(s.title, s.id) }'))
        .to eq('for s in sections where type ~= "*.clause" { entry(s.title, s.id) }')
      expect(round_trip('model.describe("x")')).to eq('model.describe("x")')
    end

    it 're-parses to the same canonical text' do
      [
        'sections[type ~= "*.clause"]',
        'count(sections) > 0',
        'not count(sections) == 0',
        'for s in sections where type ~= "*.clause" { entry(s.title, s.id) }',
        'this.path',
        'join([s.title, s.type], ":")'
      ].each do |text|
        rendered = round_trip(text)

        expect(described_class::Display.render(parser.parse(rendered))).to eq(rendered)
      end
    end

    it 'escapes a string literal' do
      rendered = described_class::Display.render(
        Ceradoc::Selagraph::Model::LiteralExpression.new(value: 'a "b"', literal_type: 'string')
      )

      expect(rendered).to eq('"a \"b\""')
    end
  end

  describe 'the expression evaluator' do
    let(:source) do
      <<~SEL
        mode: interpretive

        ~~ Scope
        type: iso-standard.clause

        Body.

        ~~ Other
        type: other.thing

        More.
      SEL
    end
    let(:document) { Ceradoc::Selagraph.parse(source) }
    let(:diagnostics) { [] }
    let(:root) { Ceradoc::Selagraph::Context.for_document(document) }

    def vocabulary
      Ceradoc::Selagraph::Vocabulary.build([])
    end

    def sections
      Ceradoc::Selagraph::Tree.collect(document, Ceradoc::Selagraph::Model::Section)
    end

    def scope
      sections.first
    end

    def evaluate(text, context = root)
      evaluator = described_class::Evaluator.new(vocabulary: vocabulary, diagnostics: diagnostics)
      evaluator.evaluate(parser.parse(text), context)
    end

    describe 'the result algebra' do
      it 'answers a list for a document query' do
        value = evaluate('sections')

        expect(value.kind).to eq(:list)
        expect(value.data.size).to eq(2)
        expect(value.data.map(&:kind)).to eq(%i[node node])
      end

      it 'answers a node for an axis' do
        value = evaluate('this')

        expect(value.kind).to eq(:node)
        expect(value.data).to equal(document)
      end

      it 'answers a scalar for a node property' do
        value = evaluate('this.title', root.push(scope))

        expect(value.kind).to eq(:scalar)
        expect(value.data).to eq('Scope')
      end

      it 'answers an empty value for an unresolved path' do
        value = evaluate('nope.missing')

        expect(value.kind).to eq(:empty)
        expect(value).to be_empty
      end
    end

    describe 'paths and axes' do
      it 'walks a path through the document' do
        value = evaluate('sections.title')

        expect(value.data.map(&:data)).to eq(%w[Scope Other])
      end

      it 'exposes this, parent, root and doc' do
        context = root.push(scope).push(scope.blocks.first)

        expect(evaluate('this', context).data).to equal(scope.blocks.first)
        expect(evaluate('parent', context).data).to equal(scope)
        expect(evaluate('root', context).data).to equal(document)
        expect(evaluate('doc', context).data).to equal(document)
      end

      it 'answers an empty parent on the document frame' do
        expect(evaluate('parent')).to be_empty
      end

      it 'reads a node identifier from the anchor when no id is set' do
        anchored = Ceradoc::Selagraph.parse("mode: interpretive\n\n[[scope]]\n~~ Scope\n\nBody.\n")
        context = Ceradoc::Selagraph::Context.for_document(anchored)
        section = Ceradoc::Selagraph::Tree.collect(anchored, Ceradoc::Selagraph::Model::Section).first
        value = evaluate('this.id', context.push(section))

        expect(value.data).to eq('scope')
      end
    end

    describe 'predicates' do
      it 'filters a list by a predicate over the item' do
        value = evaluate('sections[type ~= "*.clause"]')

        expect(value.data.size).to eq(1)
        expect(value.data.first.data).to equal(scope)
      end

      it 'steps through a filtered list' do
        value = evaluate('sections[type ~= "*.clause"].title')

        expect(value.data.map(&:data)).to eq(['Scope'])
      end

      it 'matches with `*` and `?` globs' do
        expect(evaluate('sections[title ~= "S?ope"]').data.size).to eq(1)
        expect(evaluate('sections[title ~= "Other"]').data.size).to eq(1)
        expect(evaluate('sections[title ~= "Nothing"]').data.size).to eq(0)
      end

      it 'answers an empty list when nothing matches' do
        value = evaluate('sections[type ~= "*.nothing"]')

        expect(value).to be_empty
      end
    end

    describe 'operators' do
      it 'compares with ==, !=, <, >, <= and >=' do
        expect(evaluate('count(sections) == 2').data).to be(true)
        expect(evaluate('count(sections) != 2').data).to be(false)
        expect(evaluate('count(sections) > 1').data).to be(true)
        expect(evaluate('count(sections) < 1').data).to be(false)
        expect(evaluate('count(sections) >= 2').data).to be(true)
        expect(evaluate('count(sections) <= 1').data).to be(false)
      end

      it 'combines with and, or and not' do
        expect(evaluate('count(sections) == 2 and count(sections) > 1').data).to be(true)
        expect(evaluate('count(sections) == 0 or count(sections) == 2').data).to be(true)
        expect(evaluate('not count(sections) == 0').data).to be(true)
      end

      it 'compares an unresolved path as unequal' do
        expect(evaluate('nope == "x"').data).to be(false)
        expect(evaluate('nope != "x"').data).to be(true)
      end

      it 'answers empty for a match or an ordering on an unresolved path' do
        expect(evaluate('nope ~= "x"')).to be_empty
        expect(evaluate('nope > 1')).to be_empty
      end

      it 'compares lists' do
        expect(evaluate('sections.title == ["Scope", "Other"]').data).to be(true)
        expect(evaluate('sections.title == []').data).to be(false)
      end
    end

    describe 'comprehensions' do
      it 'iterates, filters and maps' do
        value = evaluate('for s in sections where type ~= "*.clause" { s.title }')

        expect(value.kind).to eq(:list)
        expect(value.data.map(&:data)).to eq(['Scope'])
      end

      it 'binds the loop variable and the item as this' do
        titles = evaluate('for s in sections { s.title }').data.map(&:data)
        joined = evaluate('for s in sections { join([this.title, s.type], ":") }').data.map(&:data)

        expect(titles).to eq(%w[Scope Other])
        expect(joined).to eq(['Scope:iso-standard.clause', 'Other:other.thing'])
      end
    end

    describe 'built-in functions' do
      it 'counts a list, a node and the empty value' do
        expect(evaluate('count(sections)').data).to eq(2)
        expect(evaluate('count(this)').data).to eq(1)
        expect(evaluate('count(nope)').data).to eq(0)
      end

      it 'joins a list' do
        expect(evaluate('join(sections.title, ", ")').data).to eq('Scope, Other')
      end

      it 'builds an entry paragraph with an anchor' do
        value = evaluate('entry("Scope", "scope")')

        expect(value.kind).to eq(:node)
        expect(value.data).to be_a(Ceradoc::Selagraph::Model::Paragraph)
        expect(value.data.text).to eq('Scope')
        expect(value.data.anchors).to eq(['scope'])
      end

      it 'builds a typed section' do
        value = evaluate('section("Scope", "iso-standard.clause")')

        expect(value.data).to be_a(Ceradoc::Selagraph::Model::Section)
        expect(value.data.semantic_type).to eq('iso-standard.clause')
      end

      it 'answers text as a scalar' do
        expect(evaluate('text(42)').data).to eq('42')
      end

      it 'reports an unknown function as a diagnostic' do
        value = evaluate('nope("x")')

        expect(value).to be_empty
        expect(diagnostics.map(&:code)).to eq([:unknown_function])
      end
    end

    describe 'introspection' do
      let(:module_source) do
        <<~SEL
          module iso-standard {
            type clause extends section { requires: title, allows: [paragraph, list] }
          }
        SEL
      end

      def declaration
        Ceradoc::Selagraph.parse(module_source).blocks.first
      end

      def vocabulary
        Ceradoc::Selagraph::Vocabulary.build([declaration])
      end

      it 'lists the available types' do
        value = evaluate('types.available')

        expect(value.kind).to eq(:list)
        expect(value.data.map(&:data)).to eq(['iso-standard.clause'])
      end

      it 'lists the loaded modules' do
        value = evaluate('modules.loaded')

        expect(value.data.map(&:data)).to eq(['iso-standard'])
      end

      it 'answers this.path with a stable structural address' do
        context = root.push(scope)

        expect(evaluate('this.path', context).data).to eq('doc.blocks[1]')
        expect(evaluate('this.path', context.push(scope.blocks.first)).data)
          .to eq('doc.blocks[1].blocks[0]')
        expect(evaluate('this.path').data).to eq('doc')
      end

      it 'answers this.type with the semantic type, or the model kind' do
        context = root.push(scope)

        expect(evaluate('this.type', context).data).to eq('iso-standard.clause')
        expect(evaluate('this.type', context.push(scope.blocks.first)).data).to eq('paragraph')
      end

      it 'describes a declared type' do
        value = evaluate('model.describe("iso-standard.clause")')

        expect(value.data)
          .to eq('type iso-standard.clause extends section; requires: title; allows: paragraph, list')
      end

      it 'reports an unknown type as a diagnostic' do
        value = evaluate('model.describe("iso-standard.nope")')

        expect(value).to be_empty
        expect(diagnostics.map(&:code)).to eq([:unknown_type])
        expect(diagnostics.first.message).to include('iso-standard.nope')
      end
    end
  end
end
