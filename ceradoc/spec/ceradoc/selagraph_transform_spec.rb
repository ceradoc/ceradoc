# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::Selagraph::Transform do
  let(:fixture_dir) { File.expand_path('../fixtures/selagraph', __dir__) }
  let(:rice) { File.read(File.join(fixture_dir, 'rice.sel')) }
  let(:sample) { File.read(File.join(fixture_dir, 'sample.sel')) }

  # Walk every model-typed attribute breadth-first; an identity-keyed Hash is
  # the visited set so a shared node is not walked twice.
  def deep_collect(node, klass)
    out = []
    queue = [node]
    seen = {}.compare_by_identity
    until queue.empty?
      current = queue.shift
      next unless current.is_a?(Ceradoc::CoreModel::Base)
      next if seen[current]

      seen[current] = true
      out << current if current.is_a?(klass)
      current.class.attributes.each_key do |name|
        queue.concat(Array(current.public_send(name)))
      end
    end
    out
  end

  # The flat text an inline node carries: TextContent keeps it in `text`,
  # every other inline in `content`.
  def inline_text(node)
    node.is_a?(Ceradoc::CoreModel::TextContent) ? node.text : node.content
  end

  describe 'ToCoreModel' do
    subject(:core) { described_class::ToCoreModel.transform(model) }

    context 'with the document frame' do
      let(:model) do
        Ceradoc::Selagraph.parse(<<~SEL)
          #!/usr/bin/env selagraph

          `preamble

          use iso-standard

          meta {
            language: en
          }

          iso-standard.meta {
            identifier {
              docnumber: 17301
            }
          }

          iso-standard {
            table.caption: Table
          }
        SEL
      end

      it 'folds the frame into typed metadata and element attributes' do
        expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
        expect(core.attributes['selagraph.shebang']).to eq('/usr/bin/env selagraph')
        expect(core.attributes['selagraph.preamble']).to eq('preamble')
        expect(core.attributes['meta.language']).to eq('en')
        expect(core.attributes['iso-standard.meta.identifier.docnumber']).to eq('17301')
        names = Array(core.element_attributes).map(&:name)
        expect(names).to include('use', 'config.iso-standard.table.caption')
      end
    end

    context 'with a typed section' do
      let(:model) { Ceradoc::Selagraph.parse("~~ Scope\ntype: iso-standard.section.scope\n\ntext\n") }

      it 'carries the declared semantic type as a typed element attribute' do
        section = core.children.first
        expect(section).to be_a(Ceradoc::CoreModel::SectionElement)
        attribute = Array(section.element_attributes).find { |item| item.name == 'type' }
        expect(attribute.value).to eq('iso-standard.section.scope')
      end
    end

    context 'with a PSV table' do
      let(:model) do
        Ceradoc::Selagraph.parse(<<~SEL)
          [cols="<,^"]
          .Label
          |===
          .2+|Defect 4+^| Maximum +
          stem:[w_max]
          5+a| AsciiDoc h| Header .^| Top
          |===
        SEL
      end

      it 'carries the cell format parts and table attributes as typed data' do
        table = core.children.first

        expect(table).to be_a(Ceradoc::CoreModel::Table)
        expect(table.title).to eq('Label')
        expect(table.cols).to eq(['<', '^'])
        expect(table.rows.first.cells.map do |cell|
          [cell.content, cell.colspan, cell.rowspan, cell.alignment, cell.style, cell.header]
        end).to eq([
                     ['Defect', nil, 2, nil, nil, false],
                     ["Maximum +\nstem:[w_max]", 4, nil, 'center', nil, false]
                   ])
        expect(table.rows.last.cells.map do |cell|
          [cell.content, cell.colspan, cell.alignment, cell.vertical_alignment, cell.style, cell.header]
        end).to eq([
                     ['AsciiDoc', 5, nil, nil, 'asciidoc', false],
                     ['Header', nil, nil, nil, nil, true],
                     ['Top', nil, nil, 'middle', nil, false]
                   ])
      end
    end

    context 'with a review annotation' do
      let(:model) do
        Ceradoc::Selagraph.parse("review(name: ISO, date: 20170101) {\nA note.\n}\n")
      end

      it 'maps onto the annotation node CoreModel already has' do
        annotation = core.children.first
        expect(annotation).to be_a(Ceradoc::CoreModel::AnnotationBlock)
        expect(annotation.annotation_type).to eq('review')
        expect(annotation.annotation_label).to eq('ISO')
      end
    end

    context 'with a method call' do
      let(:model) { Ceradoc::Selagraph.parse("iso-standard.normref.boilerplate(only: below)\n") }

      it 'passes the source spelling through without inventing a discriminator' do
        pass = core.children.first
        expect(pass).to be_a(Ceradoc::CoreModel::PassBlock)
        expect(pass.content).to eq("iso-standard.normref.boilerplate(only: below)\n")
      end
    end

    context 'with an insertion and interpolations' do
      let(:model) do
        Ceradoc::Selagraph.parse(<<~SEL)
          <iso-standard.foreword.boilerplate>

          ISO { iso-standard.meta.identifier.docnumber } series.
        SEL
      end

      it 'passes an insertion through and maps an interpolation to a typed span' do
        expect(core.children.first).to be_a(Ceradoc::CoreModel::PassBlock)
        expect(core.children.first.content).to eq("<iso-standard.foreword.boilerplate>\n")
        span = deep_collect(core, Ceradoc::CoreModel::SpanElement).first
        expect(span.content).to eq('iso-standard.meta.identifier.docnumber')
        expect(Array(span.element_attributes).first.name).to eq('interpolate')
      end
    end

    context 'with a document title' do
      let(:source) do
        <<~SEL
          = Some Title

          Hello body.

          ~~ Section

          More text.
        SEL
      end
      let(:model) { Ceradoc::Selagraph.parse(source) }

      it 'takes the title and keeps the blocks under it as the body' do
        expect(core.title).to eq('Some Title')
        expect(core.children.map(&:class)).to eq([Ceradoc::CoreModel::ParagraphBlock,
                                                  Ceradoc::CoreModel::SectionElement])
        expect(core.children.first.content).to eq('Hello body.')
        expect(core.children.last.title).to eq('Section')
        expect(core.children.last.children.first.content).to eq('More text.')
      end

      it 'keeps the frame that follows the title' do
        document = Ceradoc::Selagraph.parse("= Some Title\n\nmeta {\n  language: en\n}\n\nBody.\n")
        transformed = described_class::ToCoreModel.transform(document)
        expect(transformed.attributes['meta.language']).to eq('en')
        expect(transformed.children.map(&:class)).to eq([Ceradoc::CoreModel::ParagraphBlock])
      end

      it 'round-trips with its body' do
        out = Ceradoc.convert(source, from: :selagraph, to: :selagraph)
        expect(out).to include("= Some Title\n\nHello body.")
        expect(out).to include('~~ Section')
        expect(out).to include('More text.')

        # The body is still there on a second pass, so the first one carried
        # the whole document rather than a title and a stub.
        expect(Ceradoc.convert(out, from: :selagraph, to: :selagraph)).to eq(out)
      end

      it 'reaches AsciiDoc and Markdown with the body present' do
        adoc = Ceradoc.convert(source, from: :selagraph, to: :asciidoc)
        expect(adoc).to include('Hello body.')
        expect(adoc).to include('More text.')

        md = Ceradoc.convert(source, from: :selagraph, to: :markdown)
        expect(md).to include('Hello body.')
        expect(md).to include('More text.')
      end
    end

    context 'with inline styles' do
      let(:model) { Ceradoc::Selagraph.parse("prose *bold* and _italic_ and `mono` here\n") }

      it 'carries the flat text of every styled run in content' do
        expect(core.children.first.children.map { |node| [node.class, inline_text(node)] })
          .to contain_exactly(
            [Ceradoc::CoreModel::TextContent, 'prose '],
            [Ceradoc::CoreModel::BoldElement, 'bold'],
            [Ceradoc::CoreModel::TextContent, ' and '],
            [Ceradoc::CoreModel::ItalicElement, 'italic'],
            [Ceradoc::CoreModel::TextContent, ' and '],
            [Ceradoc::CoreModel::MonospaceElement, 'mono'],
            [Ceradoc::CoreModel::TextContent, ' here']
          )
      end

      it 'keeps the styled run text when it is written to Markdown' do
        md = Ceradoc.convert("prose *bold* and _italic_ and `mono` here\n", from: :selagraph,
                                                                            to: :markdown)
        expect(md).to include('**bold**')
        expect(md).to include('*italic*')
        expect(md).to include('`mono`')
      end
    end

    context 'with prose' do
      let(:model) do
        Ceradoc::Selagraph.parse(<<~SEL)
          ~~ Scope

          *one* and _two_ and `three` and <<xref>> and stem:[w].

          [source,ruby]
          --
          puts 1
          --

          [stem]
          ++++
          r = 1 %
          ++++

          [quote, ISO]
          _____
          quoted
          _____
        SEL
      end

      it 'maps every prose construct to its CoreModel class' do
        classes = deep_collect(core, Ceradoc::CoreModel::Base).map(&:class).uniq
        expect(classes).to include(Ceradoc::CoreModel::BoldElement,
                                   Ceradoc::CoreModel::ItalicElement,
                                   Ceradoc::CoreModel::MonospaceElement,
                                   Ceradoc::CoreModel::CrossReferenceElement,
                                   Ceradoc::CoreModel::StemElement,
                                   Ceradoc::CoreModel::SourceBlock,
                                   Ceradoc::CoreModel::StemBlock,
                                   Ceradoc::CoreModel::QuoteBlock)
        source = deep_collect(core, Ceradoc::CoreModel::SourceBlock).first
        expect(source.language).to eq('ruby')
      end
    end
  end

  describe 'FromCoreModel' do
    it 'rebuilds a method call from its passed-through spelling' do
      source = "iso-standard.normref.boilerplate(only: below)\n"
      core = Ceradoc::Selagraph.parse_to_core(source)
      model = described_class::FromCoreModel.transform(core)
      call = model.blocks.first
      expect(call).to be_a(Ceradoc::Selagraph::Model::MethodCall)
      expect(call.path).to eq('iso-standard.normref.boilerplate')
      expect(call.arguments.first.value).to eq('below')
    end

    it 'rebuilds the document frame' do
      source = "#!/usr/bin/env selagraph\n\n`preamble\n\nuse iso-standard\n\nmeta {\n  language: en\n}\n"
      model = described_class::FromCoreModel.transform(Ceradoc::Selagraph.parse_to_core(source))
      expect(model.shebang.text).to eq('/usr/bin/env selagraph')
      classes = model.blocks.map(&:class)
      expect(classes).to include(Ceradoc::Selagraph::Model::Preamble,
                                 Ceradoc::Selagraph::Model::ModuleImport,
                                 Ceradoc::Selagraph::Model::MetadataBlock)
      metadata = model.blocks.find { |node| node.is_a?(Ceradoc::Selagraph::Model::MetadataBlock) }
      expect(metadata.entries.first.key).to eq('language')
    end

    it 'rebuilds a review annotation with its arguments' do
      source = "review(name: ISO, date: 20170101) {\nA note.\n}\n"
      model = described_class::FromCoreModel.transform(Ceradoc::Selagraph.parse_to_core(source))
      review = model.blocks.first
      expect(review).to be_a(Ceradoc::Selagraph::Model::ReviewAnnotation)
      expect(review.argument_value('name')).to eq('ISO')
      expect(review.argument_value('date')).to eq('20170101')
    end

    it 'reads a section semantic type back off the typed attribute' do
      source = "~~ Scope\ntype: iso-standard.section.scope\n\ntext\n"
      model = described_class::FromCoreModel.transform(Ceradoc::Selagraph.parse_to_core(source))
      section = model.blocks.first
      expect(section.semantic_type).to eq('iso-standard.section.scope')
      expect(section.title).to eq('Scope')
    end
  end

  describe 'the hub' do
    it 'converts Selagraph to AsciiDoc' do
      out = Ceradoc.convert(sample, from: :selagraph, to: :asciidoc)
      expect(out).to include('A sample in selegraph')
    end

    it 'converts Markdown to Selagraph' do
      out = Ceradoc.convert("# Title\n\nHello world.\n\n* one\n* two\n", from: :markdown,
                                                                         to: :selagraph)
      expect(out.scan('Title').size).to eq(1)
      expect(out).to include('Hello world.')
      expect(out).to include('* one')
      expect(out).to include('* two')
    end
  end
end
