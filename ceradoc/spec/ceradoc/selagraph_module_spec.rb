# frozen_string_literal: true

require 'spec_helper'

# Selagraph module authoring (#630 layer 2): a vocabulary is itself a
# Selagraph document. `module` blocks declare semantic types, metadata
# vocabularies and function signatures; a document imports a declared
# module with `use` and types its sections with the module's types — with no
# schema file outside the language.
RSpec.describe 'Selagraph module authoring' do
  let(:module_source) do
    <<~SEL
      module iso-standard {
        type clause extends section { requires: title, allows: [paragraph, list] }
        meta identifier { docnumber: string, edition: integer }
        fn boilerplate(only: below|above) -> block
      }
    SEL
  end

  let(:declaration) { Ceradoc::Selagraph.parse(module_source).blocks.first }

  describe 'the module declaration' do
    it 'parses `module` as a typed declaration' do
      expect(declaration).to be_a(Ceradoc::Selagraph::Model::ModuleDeclaration)
      expect(declaration.name).to eq('iso-standard')
    end

    it 'parses a `type` declaration with its slots and inheritance' do
      type = declaration.types.first

      expect(type).to be_a(Ceradoc::Selagraph::Model::TypeDeclaration)
      expect(type.name).to eq('clause')
      expect(type.extends).to eq('section')
      expect(type.requires).to eq(['title'])
      expect(type.allows).to eq(%w[paragraph list])
      expect(type.title_mode).to be_nil
    end

    it 'parses `title: optional|required|none` into the title mode' do
      source = "module m {\n  type clause extends section { requires: title, title: required }\n}\n"
      type = Ceradoc::Selagraph.parse(source).blocks.first.types.first

      expect(type.title_mode).to eq('required')
    end

    it 'parses a `meta` declaration into typed fields' do
      meta = declaration.metas.first

      expect(meta).to be_a(Ceradoc::Selagraph::Model::MetaDeclaration)
      expect(meta.name).to eq('identifier')
      expect(meta.fields.map { |field| [field.name, field.type] })
        .to eq([%w[docnumber string], %w[edition integer]])
    end

    it 'parses an `fn` signature with its parameters and result' do
      function = declaration.functions.first

      expect(function).to be_a(Ceradoc::Selagraph::Model::FunctionDeclaration)
      expect(function.name).to eq('boilerplate')
      expect(function.result).to eq('block')
      param = function.params.first
      expect([param.name, param.type]).to eq(['only', 'below|above'])
      expect(param.allowed_values).to eq(%w[below above])
    end

    it 'accepts a declaration with no properties' do
      source = "module m {\n  type empty {}\n}\n"
      type = Ceradoc::Selagraph.parse(source).blocks.first.types.first

      expect(type.name).to eq('empty')
      expect(type.requires).to be_empty
      expect(type.allows).to be_empty
    end

    it 'round-trips through the serializer' do
      out = Ceradoc::Selagraph::Serializer.serialize(Ceradoc::Selagraph.parse(module_source))

      expect(out).to eq(module_source)
    end

    it 'round-trips through JSON with the concrete classes restored' do
      document = Ceradoc::Selagraph.parse(module_source)
      reloaded = Ceradoc::Selagraph::Model::Document.from_json(document.to_json)
      module_declaration = reloaded.blocks.first
      type = module_declaration.types.first

      expect(module_declaration).to be_a(Ceradoc::Selagraph::Model::ModuleDeclaration)
      expect(type).to be_a(Ceradoc::Selagraph::Model::TypeDeclaration)
      expect(type.extends).to eq('section')
      expect(module_declaration.functions.first.params.first.name).to eq('only')
    end

    it 'round-trips through CoreModel' do
      core = Ceradoc::Selagraph.parse_to_core(module_source)
      rebuilt = Ceradoc.serialize(core, to: :selagraph)

      expect(core.children.first).to be_a(Ceradoc::CoreModel::PassBlock)
      expect(rebuilt).to include('module iso-standard {')
      expect(rebuilt).to include('type clause extends section { requires: title, allows: [paragraph, list] }')
      reparsed = Ceradoc::Selagraph.parse(rebuilt).blocks.first
      expect(reparsed).to be_a(Ceradoc::Selagraph::Model::ModuleDeclaration)
      expect(reparsed.types.first.requires).to eq(['title'])
    end
  end

  describe 'the vocabulary built from a declaration' do
    let(:vocabulary) { Ceradoc::Selagraph::Vocabulary.build([declaration]) }

    it 'qualifies type, meta and function names by module' do
      expect(vocabulary.type_names).to eq(['iso-standard.clause'])
      expect(vocabulary.module_names).to eq(['iso-standard'])
      expect(vocabulary.function_names).to eq(['iso-standard.boilerplate'])
    end

    it 'exposes the declared type entry' do
      type = vocabulary.type('iso-standard.clause')

      expect(type.module_name).to eq('iso-standard')
      expect(type.extends).to eq('section')
      expect(type.requires).to eq(['title'])
      expect(type.allows).to eq(%w[paragraph list])
    end

    it 'exposes the declared function signature' do
      function = vocabulary.function('iso-standard.boilerplate')

      expect(function.result).to eq('block')
      expect(function.params).to eq([%w[only below|above]])
    end

    it 'describes a declared type' do
      expect(vocabulary.describe('iso-standard.clause'))
        .to eq('type iso-standard.clause extends section; requires: title; allows: paragraph, list')
    end

    it 'returns nil for a type it does not declare' do
      expect(vocabulary.describe('iso-standard.nope')).to be_nil
      expect(vocabulary.type?('iso-standard.nope')).to be(false)
    end

    it 'is frozen and shareable' do
      expect(vocabulary).to be_frozen
      expect(Ractor.shareable?(vocabulary)).to be(true)
    end

    it 'walks an inheritance chain' do
      source = <<~SEL
        module m {
          type section { allows: [paragraph] }
          type clause extends section { allows: [list] }
        }
      SEL
      types = Ceradoc::Selagraph.parse(source).blocks.first.types
      vocabulary = Ceradoc::Selagraph::Vocabulary.build([Ceradoc::Selagraph::Model::ModuleDeclaration.new(
        name: 'm',
        types: types,
        metas: [],
        functions: []
      )])
      clause = vocabulary.type('m.clause')

      expect(clause.chain(vocabulary)).to eq(%w[m.clause m.section])
      expect(clause.allowed_slots(vocabulary)).to eq(%w[list paragraph])
    end
  end

  describe 'using a declared module' do
    let(:document_source) do
      <<~SEL
        mode: interpretive

        #{module_source}

        use iso-standard

        [[scope]]
        ~~ Scope
        type: iso-standard.clause

        This is a { parent.type }.
      SEL
    end

    it 'imports a declared module with `use` without diagnostics' do
      result = Ceradoc::Selagraph.evaluate(document_source)

      expect(result.diagnostics).to be_empty
      expect(result.vocabulary.type?('iso-standard.clause')).to be(true)
    end

    it 'types sections with the declared type' do
      result = Ceradoc::Selagraph.evaluate(document_source)
      section = Ceradoc::Selagraph::Tree.collect(result.document,
                                                 Ceradoc::Selagraph::Model::Section).first

      expect(section.semantic_type).to eq('iso-standard.clause')
      expect(Ceradoc::Selagraph::Serializer.serialize(result.document))
        .to include('This is a iso-standard.clause.')
    end

    it 'exposes the declared types and modules to introspection' do
      text = <<~SEL
        mode: interpretive

        #{module_source}

        use iso-standard

        ~~ Scope
        type: iso-standard.clause

        Types are { types.available } and modules { modules.loaded }.
      SEL
      out = Ceradoc::Selagraph::Serializer.serialize(Ceradoc::Selagraph.evaluate(text).document)

      expect(out).to include('Types are iso-standard.clause and modules iso-standard.')
    end

    it 'reports a `use` of an undeclared module' do
      result = Ceradoc::Selagraph.evaluate("mode: interpretive\n\nuse missing\n\nText.\n")

      expect(result.diagnostics.map(&:code)).to eq([:unknown_module])
      expect(result.diagnostics.first.message).to include('missing')
    end

    it 'accepts a parsed document as an externally supplied module' do
      text = "mode: interpretive\n\nuse iso-standard\n\n~~ Scope\ntype: iso-standard.clause\n\nBody.\n"
      result = Ceradoc::Selagraph.evaluate(text, modules: [Ceradoc::Selagraph.parse(module_source)])

      expect(result.diagnostics).to be_empty
      expect(result.vocabulary.type?('iso-standard.clause')).to be(true)
    end

    it 'accepts an externally supplied module' do
      text = <<~SEL
        mode: interpretive

        use iso-standard

        ~~ Scope
        type: iso-standard.clause

        The description is { model.describe("iso-standard.clause") }.
      SEL
      result = Ceradoc::Selagraph.evaluate(text, modules: [module_source])

      expect(result.diagnostics).to be_empty
      out = Ceradoc::Selagraph::Serializer.serialize(result.document)
      expect(out).to include('The description is type iso-standard.clause extends section')
    end
  end

  describe 'a declared type as a schema' do
    let(:schema_source) do
      <<~SEL
        module iso-standard {
          type clause extends section { requires: title, allows: [paragraph] }
        }
      SEL
    end

    def evaluate_with_schema(body)
      source = "mode: interpretive\n\n#{schema_source}\nuse iso-standard\n\n#{body}"
      Ceradoc::Selagraph.evaluate(source)
    end

    it 'accepts a section that conforms to its declared type' do
      result = evaluate_with_schema("~~ Scope\ntype: iso-standard.clause\n\nBody.\n")

      expect(result.diagnostics).to be_empty
    end

    it 'reports content the declared type does not allow' do
      result = evaluate_with_schema("~~ Scope\ntype: iso-standard.clause\n\nBody.\n\n* one\n")

      expect(result.diagnostics.map(&:code)).to eq([:schema_violation])
      expect(result.diagnostics.first.message).to include('iso-standard.clause does not allow list')
    end

    it 'reports a missing required title' do
      result = evaluate_with_schema("~~\ntype: iso-standard.clause\n\nBody.\n")

      expect(result.diagnostics.map(&:code)).to eq([:schema_violation])
      expect(result.diagnostics.first.message).to include('requires a title')
    end

    it 'reports a slot the declared type requires but the section lacks' do
      source = "mode: interpretive\n\n#{schema_source}\nuse iso-standard\n\n~~ Scope\ntype: iso-standard.clause\n"
      text = source.sub('requires: title', 'requires: [title, paragraph]')
      result = Ceradoc::Selagraph.evaluate(text)

      expect(result.diagnostics.map(&:message)).to include('iso-standard.clause requires paragraph')
    end

    it 'reports a title the declared type forbids' do
      source = "mode: interpretive\n\n#{schema_source}\nuse iso-standard\n\n~~ Scope\ntype: iso-standard.clause\n\nBody.\n"
      text = source.sub('requires: title, allows: [paragraph]', 'title: none, allows: [paragraph]')
      result = Ceradoc::Selagraph.evaluate(text)

      expect(result.diagnostics.map(&:message)).to include('iso-standard.clause allows no title')
    end

    it 'ignores untyped sections and types it does not declare' do
      result = evaluate_with_schema("~~ Plain\n\nBody.\n\n~~ Other\ntype: other.thing\n\nMore.\n")

      expect(result.diagnostics).to be_empty
    end
  end
end
