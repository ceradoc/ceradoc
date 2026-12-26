# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe Ceradoc::Selagraph do
  let(:fixture_dir) { File.expand_path('../fixtures/selagraph', __dir__) }
  let(:rice) { File.read(File.join(fixture_dir, 'rice.sel')) }
  let(:sample) { File.read(File.join(fixture_dir, 'sample.sel')) }

  def deep_collect(node, klass, seen = {}.compare_by_identity, out = [])
    return out unless node.is_a?(Ceradoc::CoreModel::Base)
    return out if seen[node]

    seen[node] = true
    out << node if node.is_a?(klass)
    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      Array(value).each { |item| deep_collect(item, klass, seen, out) }
    end
    out
  end

  def model_kinds(node, klass, out = [])
    return out unless node.is_a?(Ceradoc::Selagraph::Model::Base)

    out << node if node.is_a?(klass)
    node.class.attributes.each_key do |name|
      Array(node.public_send(name)).each { |item| model_kinds(item, klass, out) }
    end
    out
  end

  def model_classes(node, out = [])
    return out unless node.is_a?(Ceradoc::Selagraph::Model::Base)

    out << node.class
    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      Array(value).each { |item| model_classes(item, out) }
    end
    out
  end

  describe 'registration' do
    it 'registers the format with its aliases and extension' do
      expect(described_class::FORMAT_REGISTRATION).to eq(
        name: :selagraph,
        aliases: %w[selagraph sel],
        extensions: %w[.sel]
      )
    end

    it 'is reachable through the default context' do
      expect(Ceradoc.get_format(:selagraph)).to eq(described_class)
      expect(Ceradoc.detect_format('rice.sel')).to eq(:selagraph)
    end

    it 'parses through the Ceradoc facade' do
      expect(Ceradoc.parse(sample, format: :selagraph)).to be_a(Ceradoc::CoreModel::DocumentElement)
    end
  end

  describe 'the sealed grammar artifact' do
    it 'stays in sync with the grammar source' do
      skip 'native extension unavailable' unless Ceradoc::Native.available?

      compiled = JSON.parse(
        Ceradoc::Native.compile_artifact(File.read(described_class::Parser::SOURCE_PATH), nil)
      )
      committed = JSON.parse(File.read(described_class::Parser::ARTIFACT_PATH))
      expect(compiled['semantics_hash']).to eq(committed['semantics_hash'])
      expect(compiled['source_hash']).to eq(committed['source_hash'])
    end
  end

  describe 'parsing' do
    subject(:document) { described_class.parse(source) }

    context 'with the shebang and the preamble directive' do
      let(:source) { "#!/usr/bin/env selagraph\n\n`preamble\n" }

      it 'captures both as frame nodes' do
        expect(document.shebang.text).to eq('/usr/bin/env selagraph')
        expect(document.blocks.first).to be_a(Ceradoc::Selagraph::Model::Preamble)
        expect(document.blocks.first.directive).to eq('preamble')
      end
    end

    context 'with module imports' do
      let(:source) { "use iso-standard\nuse stem\n" }

      it 'captures each declared vocabulary' do
        imports = document.blocks.grep(Ceradoc::Selagraph::Model::ModuleImport)
        expect(imports.map(&:name)).to eq(%w[iso-standard stem])
      end
    end

    context 'with a namespaced metadata block' do
      let(:source) do
        <<~SEL
          iso-standard.meta {
            title {
              lang.en {
                intro: Cereals and pulses
              }
            }
            identifier {
              docnumber: 17301
            }
            draft: true
          }
        SEL
      end

      it 'builds a namespaced metadata block with a nested entry tree' do
        block = document.blocks.first
        expect(block).to be_a(Ceradoc::Selagraph::Model::MetadataBlock)
        expect(block.namespace).to eq('iso-standard')
        expect(block.entries.map(&:key)).to eq(%w[title identifier draft])
        expect(block.entries.last.value).to eq('true')
        expect(block.entries.first.entries.first.key).to eq('lang.en')
        expect(block.entries.first.entries.first.entries.first.value).to eq('Cereals and pulses')
      end
    end

    context 'with the document-level metadata block' do
      let(:source) { "meta {\n  language: en\n}\n" }

      it 'builds an unnamespaced metadata block' do
        block = document.blocks.first
        expect(block).to be_a(Ceradoc::Selagraph::Model::MetadataBlock)
        expect(block.namespace).to be_nil
        expect(block.entries.first.key).to eq('language')
      end
    end

    context 'with module configuration using the indentation form' do
      let(:source) do
        <<~SEL
          iso-standard {

            contributor {
              technical-committee: 34, Food products
            }

            appendix:
              caption: Annex
              refsig: Annex

            section.refsig: Clause
          }
        SEL
      end

      it 'nests the indentation form exactly like the braced form' do
        config = document.blocks.first
        expect(config).to be_a(Ceradoc::Selagraph::Model::ModuleConfig)
        expect(config.module_name).to eq('iso-standard')
        appendix = config.entries.find { |entry| entry.key == 'appendix' }
        expect(appendix.entries.map(&:key)).to eq(%w[caption refsig])
        expect(appendix.entries.first.value).to eq('Annex')
        expect(config.entries.last.key).to eq('section.refsig')
      end
    end

    context 'with a typed section' do
      let(:source) { "~~ Scope\n  type: iso-standard.section.scope\n\nThis document specifies.\n" }

      it 'carries the semantic type as data on the section' do
        section = document.blocks.first
        expect(section).to be_a(Ceradoc::Selagraph::Model::Section)
        expect(section.level).to eq(2)
        expect(section.title).to eq('Scope')
        expect(section.semantic_type).to eq('iso-standard.section.scope')
        expect(section.blocks.first).to be_a(Ceradoc::Selagraph::Model::Paragraph)
      end
    end

    context 'with a title-less typed section' do
      let(:source) { "~~\ntype: iso-standard.section.normref\ntitle: Normative References\n" }

      it 'reads the bare heading and its attribute block' do
        section = document.blocks.first
        expect(section.title).to be_nil
        expect(section.semantic_type).to eq('iso-standard.section.normref')
        expect(section.declared_title).to eq('Normative References')
      end
    end

    context 'with section nesting' do
      let(:source) { "~~ One\n\n~~~ Two\n\n~~~~ Three\n\n~~ Four\n" }

      it 'nests by heading level' do
        one = document.blocks.first
        expect(one.level).to eq(2)
        expect(one.blocks.first.level).to eq(3)
        expect(one.blocks.first.blocks.first.level).to eq(4)
        expect(document.blocks.last.level).to eq(2)
      end
    end

    context 'with interpolation' do
      let(:source) { "A list of all parts in the ISO { iso-standard.meta.identifier.docnumber } series.\n" }

      it 'parses a typed interpolation node' do
        inlines = document.blocks.first.inlines
        node = inlines.find { |inline| inline.is_a?(Ceradoc::Selagraph::Model::Interpolation) }
        expect(node.path).to eq('iso-standard.meta.identifier.docnumber')
        expect(inlines.first).to be_a(Ceradoc::Selagraph::Model::Text)
      end

      it 'parses a this-qualified interpolation with a call' do
        doc = described_class.parse("{ this.iso-standard.meta.shortref.skip(:edition) }\n")
        node = doc.blocks.first.inlines.find do |inline|
          inline.is_a?(Ceradoc::Selagraph::Model::Interpolation)
        end
        expect(node.qualified?).to be(true)
        expect(node.path).to eq('this.iso-standard.meta.shortref.skip(:edition)')
      end
    end

    context 'with cross-references and insertions' do
      let(:source) { "see <hdk>, <<paddy>> and <<iso20483,section 3.1>> plus <iso-standard.foreword.boilerplate>\n" }

      it 'keeps the two bracket spellings apart' do
        inlines = document.blocks.first.inlines
        xrefs = inlines.grep(Ceradoc::Selagraph::Model::CrossReference)
        expect(xrefs.map(&:style)).to eq(%w[angle xref xref])
        expect(xrefs.map(&:target)).to eq(['hdk', 'paddy', 'iso20483,section 3.1'])
        expect(xrefs.last.locality).to eq('section 3.1')
        insertions = inlines.grep(Ceradoc::Selagraph::Model::Insertion)
        expect(insertions.map(&:target)).to eq(['iso-standard.foreword.boilerplate'])
      end
    end

    context 'with a method call' do
      let(:source) { "iso-standard.normref.boilerplate(only: below)\n" }

      it 'captures the path and the named argument' do
        call = document.blocks.first
        expect(call).to be_a(Ceradoc::Selagraph::Model::MethodCall)
        expect(call.path).to eq('iso-standard.normref.boilerplate')
        expect(call.arguments.first.name).to eq('only')
        expect(call.arguments.first.value).to eq('below')
      end
    end

    context 'with a method call carrying a statement body' do
      let(:source) do
        <<~SEL
          bibgroup.new(:normative) {
            iso712 = bib.iso(code: 712)
          }
        SEL
      end

      it 'captures the positional argument and the assignment' do
        call = document.blocks.first
        expect(call.arguments.first.value).to eq(':normative')
        assignment = call.body.first
        expect(assignment).to be_a(Ceradoc::Selagraph::Model::Assignment)
        expect(assignment.name).to eq('iso712')
        expect(assignment.expression).to eq('bib.iso(code: 712)')
      end
    end

    context 'with a review annotation' do
      let(:source) do
        <<~SEL
          review(
            name: ISO
            date: 20170101
            from: this.foreword
          ) {
          A Foreword shall appear in each document.

          For further information, see the Directives.
          }
        SEL
      end

      it 'builds a first-class annotation node' do
        review = document.blocks.first
        expect(review).to be_a(Ceradoc::Selagraph::Model::ReviewAnnotation)
        expect(review.argument_value('name')).to eq('ISO')
        expect(review.argument_value('date')).to eq('20170101')
        expect(review.argument_value('from')).to eq('this.foreword')
        expect(review.body.first).to be_a(Ceradoc::Selagraph::Model::Paragraph)
        expect(review.body.size).to eq(2)
      end
    end

    context 'with the term constructor' do
      let(:source) do
        <<~SEL
          iso-standard.term (
            term = paddy
            alt = [paddy rice, rough rice]
            definition = rice retaining its husk after threshing
            source {
              document = iso7301.section(3.1)
            }
          }
        SEL
      end

      it 'builds a term with its fields and source' do
        term = document.blocks.first
        expect(term).to be_a(Ceradoc::Selagraph::Model::Term)
        expect(term.module_name).to eq('iso-standard')
        expect(term.text).to eq('paddy')
        expect(term.alternatives).to eq(['paddy rice', 'rough rice'])
        expect(term.definition).to eq('rice retaining its husk after threshing')
        expect(term.source).to eq('iso7301.section(3.1)')
      end
    end

    context 'with a terms section' do
      let(:source) do
        <<~SEL
          ~~ Terms and Definitions
          type: iso-standard.section.terms_and_defs

          ~~~ HDK
          r: hdk
          alt: heat-damaged kernel
          def: kernel which has changed its normal colour

          NOTE: A note.

          ~~~ nitrogen content
          quantity of nitrogen determined

          source: <<iso20483,section 3.1>>
        SEL
      end

      it 'turns the declared terms section children into terms' do
        section = document.blocks.first
        expect(section.semantic_type).to eq('iso-standard.section.terms_and_defs')
        hdk, nitrogen = section.blocks.grep(Ceradoc::Selagraph::Model::Term)
        expect(hdk.anchor).to eq('hdk')
        expect(hdk.alternatives).to eq(['heat-damaged kernel'])
        expect(hdk.definition).to eq('kernel which has changed its normal colour')
        # A field line anywhere in the term body is a term field, even after
        # the definition paragraph.
        expect(nitrogen.source).to eq('<<iso20483,section 3.1>>')
        expect(nitrogen.body.first).to be_a(Ceradoc::Selagraph::Model::Paragraph)
      end
    end

    context 'with a PSV table carrying a comment between rows' do
      let(:source) do
        <<~SEL
          |===
          | a
          // a note between rows
          | b
          |===
        SEL
      end

      it 'keeps the row that follows the comment' do
        table = document.blocks.first
        expect(table).to be_a(Ceradoc::Selagraph::Model::Table)
        expect(table.rows.map { |row| row.cells.map(&:text) }).to eq([['a'], ['b']])
      end

      it 'reads the comment as its own row-loop item' do
        raw = described_class::Parser.artifact.parse('document', source.to_s)
        items = raw[:document][:blocks].first[:table][:rows]
        expect(items.map { |node| node.keys.first }).to eq(%i[row comment row])
        expect(items[1][:comment][:text].to_s.strip).to eq('a note between rows')
      end
    end

    context 'with a PSV table carrying comments around blank lines' do
      it 'keeps every row whatever the gaps are made of' do
        gaps = ["\n", "// note\n", "\n// note\n\n", "// one\n// two\n"]
        gaps.each do |gap|
          source = "|===\n| a\n#{gap}| b\n|===\n"
          table = described_class.parse(source).blocks.first
          expect(table.rows.map { |row| row.cells.map(&:text) }).to eq([['a'], ['b']])
        end
      end

      it 'closes the table on a trailing comment' do
        table = described_class.parse("|===\n| a\n// last\n|===\n").blocks.first
        expect(table).to be_a(Ceradoc::Selagraph::Model::Table)
        expect(table.rows.map { |row| row.cells.map(&:text) }).to eq([['a']])
      end
    end

    context 'with prose blocks' do
      let(:source) do
        <<~SEL
          [[anchor1]]
          .Caption
          [cols="<,^"]
          |===
          | a | b
          | c | d
          |===

          * one
          * two

          . ordered
          . list

          // a comment
          NOTE: An admonition.

          image::rice_images/rice_image1.png[]

          stem:[w]:: is the mass fraction
        SEL
      end

      it 'parses each construct with its own class' do
        classes = document.blocks.map(&:class)
        expect(classes).to eq(
          [
            Ceradoc::Selagraph::Model::Table,
            Ceradoc::Selagraph::Model::List,
            Ceradoc::Selagraph::Model::List,
            Ceradoc::Selagraph::Model::CommentLine,
            Ceradoc::Selagraph::Model::Admonition,
            Ceradoc::Selagraph::Model::Image,
            Ceradoc::Selagraph::Model::Definition
          ]
        )
      end
    end

    context 'with a bare tilde-run delimited block' do
      let(:source) do
        <<~SEL
          .Stages
          ~~~~
          .First
          image::a.png[]

          .Last
          image::b.png[]
          ~~~~
        SEL
      end

      it 'parses the body as markup, not as verbatim lines' do
        block = document.blocks.first
        expect(block.title).to eq('Stages')
        expect(block.blocks.map(&:class)).to eq(
          [Ceradoc::Selagraph::Model::Image, Ceradoc::Selagraph::Model::Image]
        )
        expect(block.blocks.first.title).to eq('First')
      end
    end

    describe 'block headers' do
      it 'attaches a header run to the block that follows it' do
        doc = described_class.parse("[[AnnexA]]\n[appendix,obligation=normative]\n~~ Determination\n\ntext\n")
        section = doc.blocks.first
        expect(section.anchors).to eq(['AnnexA'])
        expect(section.block_attributes).to eq(['appendix,obligation=normative'])
        expect(section.title).to eq('Determination')
      end
    end

    describe 'the corpus' do
      it 'parses sample.sel' do
        doc = described_class.parse(sample)
        expect(doc.blocks.first.level).to eq(0)
        expect(doc.blocks.first.title).to eq('A sample in selegraph')
      end

      it 'parses the whole of rice.sel without dropping constructs' do
        doc = described_class.parse(rice)
        classes = model_classes(doc).uniq
        expect(classes).to include(Ceradoc::Selagraph::Model::ReviewAnnotation,
                                   Ceradoc::Selagraph::Model::MetadataBlock,
                                   Ceradoc::Selagraph::Model::ModuleConfig,
                                   Ceradoc::Selagraph::Model::ModuleImport,
                                   Ceradoc::Selagraph::Model::Term,
                                   Ceradoc::Selagraph::Model::Interpolation,
                                   Ceradoc::Selagraph::Model::Insertion,
                                   Ceradoc::Selagraph::Model::CrossReference,
                                   Ceradoc::Selagraph::Model::Bibliography,
                                   Ceradoc::Selagraph::Model::Table,
                                   Ceradoc::Selagraph::Model::Admonition,
                                   Ceradoc::Selagraph::Model::DelimitedBlock)
      end

      it 'finds every typed section the corpus declares' do
        sections = model_kinds(described_class.parse(rice), Ceradoc::Selagraph::Model::Section)
        types = sections.map(&:semantic_type).compact
        expect(types.tally).to eq(
          'iso-standard.section.foreword' => 1,
          'iso-standard.section.introduction' => 1,
          'iso-standard.section.scope' => 1,
          'iso-standard.section.normref' => 1,
          'iso-standard.section.terms_and_defs' => 1,
          'iso-standard.section.clause' => 33,
          'iso-standard.section.annex' => 5,
          'iso-standard.section.bibliography' => 1
        )
      end
    end
  end

  describe 'model serialization' do
    it 'round-trips through JSON with the concrete classes restored' do
      doc = described_class.parse("~~ Scope\ntype: iso-standard.section.scope\n\ntext\n")
      reloaded = Ceradoc::Selagraph::Model::Document.from_json(doc.to_json)
      expect(reloaded.blocks.first).to be_a(Ceradoc::Selagraph::Model::Section)
      expect(reloaded.blocks.first.semantic_type).to eq('iso-standard.section.scope')
    end

    it 'freezes the TYPE_TO_CLASS registry' do
      expect(Ceradoc::Selagraph::Model::TYPE_TO_CLASS).to be_frozen
      expect(Ceradoc::Selagraph::Model::TYPE_TO_CLASS['ReviewAnnotation'])
        .to eq(Ceradoc::Selagraph::Model::ReviewAnnotation)
    end
  end
end
