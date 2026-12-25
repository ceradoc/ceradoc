# frozen_string_literal: true

require 'spec_helper'

# Selagraph evaluation (#630 layers 3, 6, 7 and 8): an interpretive document
# is evaluated — `{ … }` expressions against the context stack, `rule` blocks
# deriving content spliced as if authored, `assert` statements checked and
# reported — as a pure function of (document, modules, options).
RSpec.describe 'Selagraph evaluation' do
  def evaluate(source, **options)
    Ceradoc::Selagraph.evaluate(source, **options)
  end

  def serialize(document)
    Ceradoc::Selagraph::Serializer.serialize(document)
  end

  describe 'the evaluation result' do
    let(:source) { "mode: interpretive\n\n~~ Scope\n\nBody.\n" }

    it 'reports the mode, the document, the diagnostics and the assertions' do
      result = evaluate(source)

      expect(result).to be_a(Ceradoc::Selagraph::EvaluationResult)
      expect(result.mode).to eq('interpretive')
      expect(result.document).to be_a(Ceradoc::Selagraph::Model::Document)
      expect(result.diagnostics).to eq([])
      expect(result.assertions).to eq([])
      expect(result).to be_ok
    end

    it 'accepts a parsed model as well as source text' do
      document = Ceradoc::Selagraph.parse(source)
      result = evaluate(document)

      expect(result.mode).to eq('interpretive')
      expect(serialize(result.document)).to eq("mode: interpretive\n\n~~ Scope\nBody.\n")
    end
  end

  describe 'interpolation' do
    let(:source) do
      <<~SEL
        mode: interpretive

        [[scope]]
        ~~ Scope
        type: iso-standard.clause

        Title is { parent.title }, the clause type is { parent.type }.
      SEL
    end

    it 'evaluates `{ … }` against the context stack' do
      out = serialize(evaluate(source).document)

      expect(out).to include('Title is Scope, the clause type is iso-standard.clause.')
    end

    it 'reads `this` as the innermost node and `parent` as the node outside it' do
      source = "mode: interpretive\n\n~~ Scope\n\nPath { this.path } is a { this.type }.\n"
      out = serialize(evaluate(source).document)

      expect(out).to include('Path doc.blocks[1].blocks[0] is a paragraph.')
    end

    it 'refreshes the paragraph lines with the evaluated text' do
      result = evaluate(source)
      paragraph = Ceradoc::Selagraph::Tree.collect(result.document,
                                                   Ceradoc::Selagraph::Model::Paragraph).first

      expect(paragraph.text).to eq('Title is Scope, the clause type is iso-standard.clause.')
      expect(paragraph.inlines.none?(Ceradoc::Selagraph::Model::Interpolation)).to be(true)
    end

    it 'evaluates an interpolation in a heading' do
      source = "mode: interpretive\n\n~~ Clause { count(sections) }\n\nBody.\n"
      out = serialize(evaluate(source).document)

      # The heading is the section it belongs to, so it counts itself.
      expect(out).to include('~~ Clause 1')
    end
  end

  describe 'diagnostics' do
    it 'reports an unresolved path instead of dropping it' do
      source = "mode: interpretive\n\n~~ Scope\n\nMissing is { nope.missing }.\n"
      result = evaluate(source)

      expect(result.diagnostics.size).to eq(1)
      expect(result.diagnostics.first.code).to eq(:unresolved_path)
      expect(result.diagnostics.first.path).to eq('nope.missing')
      expect(serialize(result.document)).to include('{ nope.missing }')
      expect(result).not_to be_ok
    end

    it 'reports an expression that does not parse' do
      source = "mode: interpretive\n\n~~ Scope\n\nBroken is { this..bad }.\n"
      result = evaluate(source)

      expect(result.diagnostics.map(&:code)).to eq([:expression_error])
      expect(serialize(result.document)).to include('{ this..bad }')
    end

    it 'reports an assertion whose expression does not parse' do
      result = evaluate("mode: interpretive\n\nassert this..bad\n")

      expect(result.diagnostics.map(&:code)).to eq([:expression_error])
      expect(result.assertions.first.passed?).to be(false)
    end

    it 'reports a rule whose body does not parse' do
      source = "mode: interpretive\n\nrule broken {\n  for s in\n}\n"
      result = evaluate(source)

      expect(result.diagnostics.map(&:code)).to eq([:expression_error])
      expect(result.diagnostics.first.message).to include('rule broken')
    end
  end

  describe 'rules' do
    let(:source) do
      <<~SEL
        mode: interpretive

        [[scope]]
        ~~ Scope
        type: iso-standard.clause

        Body.

        rule toc {
          for s in sections where type ~= "*.clause" { entry(s.title, s.id) }
        }

        Trailing.
      SEL
    end

    it 'derives content and splices it after the rule as if authored' do
      out = serialize(evaluate(source).document)

      expect(out).to include("rule toc {\n  for s in sections where type ~= \"*.clause\" { entry(s.title, s.id) }\n}\n\n[[scope]]\nScope\n")
      expect(out).to include('Trailing.')
    end

    it 'splices the product of each rule in declaration order' do
      text = <<~SEL
        mode: interpretive

        rule first {
          text("one")
        }

        rule second {
          text("two")
        }
      SEL
      out = serialize(evaluate(text).document)

      expect(out).to match(/rule first.*\none\n\nrule second.*\ntwo/m)
    end

    it 'derives a document that round-trips to the same model' do
      derived = serialize(evaluate(source).document)

      expect(serialize(Ceradoc::Selagraph.parse(derived))).to eq(derived)
    end

    it 'is idempotent: evaluating the derived document derives nothing new' do
      derived = serialize(evaluate(source).document)
      again = serialize(evaluate(derived).document)

      expect(again).to eq(derived)
    end

    it 'derives sections a later rule can match' do
      text = <<~SEL
        mode: interpretive

        ~~ Scope
        type: iso-standard.clause

        rule expand {
          for s in sections where type ~= "*.clause" { section(s.title, "iso-standard.clause") }
        }

        rule announce {
          text(count(sections[type ~= "*.clause"]))
        }
      SEL
      result = evaluate(text, options: { max_depth: 2 })

      expect(result.diagnostics.map(&:code)).to eq([:rule_depth_exceeded])
      # The announcing rule counts the clauses the expanding rule derived in
      # the pass before it.
      expect(serialize(result.document)).to include("rule announce {\n  text(count(sections[type ~= \"*.clause\"]))\n}\n\n2\n")
    end

    it 'enforces the depth bound and reports it when it is hit' do
      text = <<~SEL
        mode: interpretive

        ~~ Start
        type: iso-standard.clause

        rule expand {
          for s in sections where type ~= "*.clause" { section(s.title, "iso-standard.clause") }
        }
      SEL
      result = evaluate(text, options: { max_depth: 3 })

      expect(result.diagnostics.size).to eq(1)
      diagnostic = result.diagnostics.first
      expect(diagnostic.code).to eq(:rule_depth_exceeded)
      expect(diagnostic.message).to include('3')
      expect(serialize(result.document).scan('~~ Start').size).to eq(4)
    end

    it 'stops at the default bound' do
      text = <<~SEL
        mode: interpretive

        ~~ Start

        rule grow {
          for s in sections { section(s.title) }
        }
      SEL
      result = evaluate(text)

      expect(result.diagnostics.map(&:code)).to eq([:rule_depth_exceeded])
      expect(result.diagnostics.first.message).to include('8')
    end

    describe 'an authored `depth:` bound' do
      let(:source) do
        <<~SEL
          mode: interpretive

          ~~ Start

          rule expand depth: 2 {
            for s in sections { section(s.title) }
          }
        SEL
      end

      it 'reads the bound as part of the rule declaration' do
        rule = Ceradoc::Selagraph::Tree
               .collect(Ceradoc::Selagraph.parse(source), Ceradoc::Selagraph::Model::RuleDeclaration)
               .first

        expect(rule.depth).to eq(2)
      end

      it 'derives at most that many times and reports the bound it hit' do
        result = evaluate(source)

        expect(result.diagnostics.map(&:code)).to eq([:rule_depth_exceeded])
        expect(result.diagnostics.first.message)
          .to eq('rule expand recursion depth bound (2) exceeded')
        # The authored section and the two derivations the bound allows.
        expect(serialize(result.document).scan('~~ Start').size).to eq(3)
      end

      it 'does not report a rule that settled within its bound' do
        text = <<~SEL
          mode: interpretive

          [[scope]]
          ~~ Scope

          rule toc depth: 1 {
            for s in sections { entry(s.title, s.id) }
          }
        SEL
        result = evaluate(text)

        expect(result.diagnostics).to eq([])
        expect(serialize(result.document)).to include("[[scope]]\nScope\n")
      end

      it 'is overruled by a tighter `max_depth` option' do
        text = source.sub('depth: 2', 'depth: 6')

        expect(evaluate(text, options: { max_depth: 2 }).diagnostics.map(&:message))
          .to eq(['rule recursion depth bound (2) exceeded'])
      end

      it 'survives the round trip, so the bound stays in the document' do
        derived = serialize(evaluate(source).document)

        expect(derived).to include("rule expand depth: 2 {\n")
        expect(serialize(Ceradoc::Selagraph.parse(derived))).to eq(derived)
      end
    end
  end

  describe 'executable conformance' do
    let(:source) do
      <<~SEL
        mode: interpretive

        ~~ Scope
        type: iso-standard.clause

        assert count(sections[type ~= "*.clause"]) == 1
        assert count(sections) > 5
        assert types.available == []
      SEL
    end

    it 'evaluates every assertion' do
      result = evaluate(source)

      expect(result.assertions.size).to eq(3)
      expect(result.assertions.map(&:passed?)).to eq([true, false, true])
    end

    it 'names the assertion in a failure' do
      result = evaluate(source)

      expect(result.assertion_failures.size).to eq(1)
      expect(result.failed_assertion_messages)
        .to eq(['assertion failed: count(sections) > 5'])
      expect(result).not_to be_ok
    end

    it 'reports a passing document as ok' do
      result = evaluate("mode: interpretive\n\n~~ Scope\n\nassert count(sections) == 1\n")

      expect(result.assertions_passed?).to be(true)
      expect(result).to be_ok
    end

    it 'reads assertions written inside a section' do
      text = "mode: interpretive\n\n~~ Scope\n\nassert parent.title == \"Scope\"\n"
      result = evaluate(text)

      expect(result.assertions.first).to be_passed
    end
  end

  describe 'purity' do
    let(:source) do
      <<~SEL
        mode: interpretive

        ~~ Scope
        type: iso-standard.clause

        There are { count(sections) } sections.

        rule toc {
          for s in sections where type ~= "*.clause" { entry(s.title, s.id) }
        }

        assert count(sections) == 1
      SEL
    end

    it 'does not mutate the document it is given' do
      document = Ceradoc::Selagraph.parse(source)
      before = document.to_json

      Ceradoc::Selagraph.evaluate(document)

      expect(document.to_json).to eq(before)
      expect(Ceradoc::Selagraph::Tree.collect(document,
                                              Ceradoc::Selagraph::Model::RuleDeclaration).size).to eq(1)
    end

    it 'returns a new document' do
      document = Ceradoc::Selagraph.parse(source)
      result = Ceradoc::Selagraph.evaluate(document)

      expect(result.document).not_to equal(document)
    end

    it 'is repeatable: the same input yields the same result' do
      first = evaluate(source)
      second = evaluate(source)

      expect(serialize(second.document)).to eq(serialize(first.document))
      expect(second.assertions.map(&:source)).to eq(first.assertions.map(&:source))
      expect(second.assertions.map(&:passed?)).to eq(first.assertions.map(&:passed?))
      expect(second.diagnostics).to eq(first.diagnostics)
    end

    it 'is deterministic across documents derived from the same source' do
      first = evaluate(source)
      second = evaluate(serialize(first.document))

      expect(serialize(second.document)).to eq(serialize(first.document))
    end
  end
end
