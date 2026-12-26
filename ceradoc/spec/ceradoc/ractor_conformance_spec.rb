# frozen_string_literal: true

require 'spec_helper'
require 'tempfile'
require 'tmpdir'
require 'stringio'
require 'json'
require 'zip'

WINDOWS = /mingw|mswin|windows/.match?(Gem::Platform.local.os)

# Ractor conformance (#582).
#
# Every piece of operating state — formats, hooks, configuration, lint
# rules, validation schema — lives in a Ceradoc::Context, and the
# module-level API runs on a default Context created per Ractor. Global
# read-only content (frozen format tables, model registries, sealed
# grammar artifacts) is shared by every Ractor; derived native caches are
# Ractor-local and shared by the Ractor's fibers. Native model
# materialization instantiates nested nodes from their wire discriminator,
# so a worker does not depend on main-Ractor class metadata. The one
# third-party limit (Liquid cannot run outside the main Ractor) surfaces as
# a clear contract error instead of an isolation error.
module RactorConformanceProbe
  # One API operation per message, run inside the Ractor. Returns plain
  # data (strings, arrays) so the result can leave the Ractor.
  RUN = proc do |message|
    operation, *args = message
    case operation
    when :native_convert
      Ceradoc.convert(args.first, from: :markdown, to: :asciidoc)
    when :detect
      Ceradoc.detect_format(args.first).to_s
    when :hooks
      Ceradoc::Hooks.register(:before_parse) { |content, **| content.sub('Title', 'Hooked Title') }
      Ceradoc::Hooks.invoke(:before_parse, args.first, format: :markdown).lines.first.strip
    when :config
      Ceradoc.configure { |config| config.output.default_format = :adoc }
      Ceradoc.config.output.default_format.to_s
    when :register_format
      format_module = Module.new do
        extend Ceradoc::FormatModule::Interface

        def self.parse_to_core(text)
          Ceradoc::CoreModel::DocumentElement.new(title: text)
        end

        def self.serialize(_model, **)
          ''
        end
      end
      Ceradoc.register_format(:probe, format_module, extensions: ['.probe'])
      [Ceradoc.registered_formats.include?(:probe),
       Ceradoc.detect_format('x.probe').to_s,
       Ceradoc.parse_format?(:probe)].join('/')
    when :context
      context = Ceradoc::Context.new
      context.hooks.register(:before_parse) { |content, **| content.sub('Title', 'Context Title') }
      [context.hooks.invoke(:before_parse, args.first, format: :markdown).lines.first.strip,
       Ceradoc.context.hooks.invoke(:before_parse, args.first, format: :markdown).lines.first.strip,
       context.registry.list.size == Ceradoc.registered_formats.size].join('|')
    when :parse
      format, text = args
      Ceradoc.parse(text, format: format).to_json
    when :parse_odt
      Ceradoc.parse(args.first, format: :odt).to_json
    when :parse_docx
      Ceradoc.parse(args.first, format: :docx).to_json
    when :serialize_docx
      core = Ceradoc.parse(args.first, format: :markdown)
      Ceradoc.serialize(core, to: :docx).class.name
    when :serialize_oscal
      output_format, text = args
      core = Ceradoc.parse(text, format: :markdown)
      Ceradoc.serialize(core, to: :oscal, format: output_format,
                              uuid: '11111111-1111-5111-8111-111111111111')
    when :mirror_roundtrip
      hash = JSON.parse(args.first)
      rebuilt = Ceradoc::Mirror.from_hash(hash)
      Ceradoc::Mirror::MirrorToCoreModel.new.call(rebuilt).to_json
    when :resolve_includes
      core = Ceradoc.parse("include::child.md[]\n", format: :markdown)
      Ceradoc.resolve_includes(core, base_dir: args.first).to_json
    when :resolve_references
      core = Ceradoc.parse(args.first, format: :asciidoc)
      catalog = Ceradoc::Reference::Catalog::Local.from_doc(core)
      presentation = Ceradoc::Reference::Presentation::SingleDocument.new
      Ceradoc.resolve_references(
        core, catalog: catalog, presentation: presentation,
              materialize: true, format: :html
      ).to_json
    when :register_mirror_builder
      builder = Class.new(Ceradoc::Mirror::ReverseBuilder::Base) do
        registers('ractor_probe_type')
      end
      Ceradoc::Mirror::ReverseBuilder.lookup('ractor_probe_type').equal?(builder)
    when :register_admonition
      styles = Ceradoc::AsciiDoc::Transform::ElementTransformers::AdmonitionStyles
      styles.register('ractor_probe')
      [styles.admonition?('RACTOR_PROBE'), styles.all_styles.include?('ractor_probe')].join('/')
    when :parse_all
      args.first.to_h { |format, text| [format, Ceradoc.parse(text, format: format).to_json] }
    when :parse_models
      format, text = args
      case format
      when :markdown then Ceradoc::Markdown.parse(text).blocks.map { |block| block.class.name }
      when :asciidoc then Ceradoc::AsciiDoc.parse(text).class.name
      when :cham then Ceradoc::Cham.parse(text).to_json
      when :latex then Ceradoc::Latex.parse(text).to_json
      end
    when :serialize
      Ceradoc.serialize(Ceradoc.parse(args.first, format: :markdown), to: :asciidoc)
    when :serialize_all
      core = Ceradoc.parse(args.first, format: :markdown)
      {
        markdown: Ceradoc.serialize(core, to: :markdown),
        asciidoc: Ceradoc.serialize(core, to: :asciidoc),
        mirror_json: Ceradoc.serialize(core, to: :mirror_json)
      }
    when :lint
      Ceradoc::Lint.run(args.first, format: :markdown).map(&:code)
    when :fiber_state
      contexts = []
      caches = []
      2.times do
        Fiber.new do
          contexts << Ceradoc.context.object_id
          caches << Ceradoc::RactorSupport.fetch(:fiber_probe) { [] }.object_id
        end.resume
      end
      [contexts.uniq.size, caches.uniq.size]
    when :html
      begin
        Ceradoc::Html::Renderer.new
        'renderer built'
      rescue Ceradoc::Error => e
        e.message
      end
    when :save_docx
      core = Ceradoc.parse(args.first, format: :markdown)
      Tempfile.create(['ractor-docx-save', '.docx']) do |file|
        Ceradoc::Docx.serialize(core, output_path: file.path)
        'saved'
      rescue Ceradoc::Error => e
        e.message
      end
    when :schema_generated
      begin
        Ceradoc::Markdown::Schema.generated_class('Paragraph')
        'generated'
      rescue Ceradoc::Error => e
        e.message
      end
    when :native_layers
      Ceradoc::Native::LayerCatalog.registered_layers
    when :native_materialize
      layer, wire = args
      Ceradoc::Native::Materializer.from_json(layer, wire).to_json
    when :selagraph_evaluate
      result = Ceradoc::Selagraph.evaluate(args.first)
      [result.mode,
       Ceradoc::Selagraph::Serializer.serialize(result.document),
       result.diagnostics.map(&:to_s).join('|'),
       result.assertions.map { |assertion| assertion.passed? ? 'pass' : 'fail' }.join(',')].join("\n--\n")
    when :selagraph_tables
      document = Ceradoc::Selagraph.parse(args.first)
      vocabulary = Ceradoc::Selagraph::Vocabulary.build(
        Ceradoc::Selagraph::Tree.collect(document, Ceradoc::Selagraph::Model::ModuleDeclaration)
      )
      [Ractor.shareable?(vocabulary),
       Ractor.shareable?(Ceradoc::Selagraph::Model::TYPE_TO_CLASS),
       Ractor.shareable?(Ceradoc::Selagraph::Expression::Evaluator::DOCUMENT_QUERIES)].join('/')
    when :batch_convert_all
      inputs = args.first.map { |content| Ceradoc::Batch::Input.new(text: content) }
      batch = Ceradoc::Batch.new(workers: 2)
      results = batch.convert_all(inputs, from: :markdown, to: :asciidoc)
      JSON.generate([batch.execution.to_s, results.map(&:ok?), results.map(&:output)])
    end
  end
end

RSpec.describe 'Ractor conformance',
               if: RUBY_ENGINE == 'ruby' && defined?(Ractor) && !WINDOWS do
  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  def in_ractor(*message)
    ractor_value(Ractor.new(message, &RactorConformanceProbe::RUN))
  end

  let(:markdown) { "# Title\n\nHello *world*.\n\n- a\n- b\n" }
  let(:asciidoc) { "= Title\n\nHello *world*.\n\n* a\n* b\n" }
  let(:cham) do
    "---\nid: 1\ntitle: 試\ngenre: prose\n---\n\n{1}泉眼{/1}無聲\n\n## 注釋\n{1} meaning [泉眼]\n"
  end
  let(:latex) { "\\documentclass{article}\n\\begin{document}\n\\section{Sec}\nHello.\n\\end{document}\n" }
  let(:texts) { { markdown: markdown, asciidoc: asciidoc, cham: cham, latex: latex } }

  def lint_file
    @lint_file ||= Tempfile.new(['ractor-lint', '.md']).tap do |file|
      file.write("# Title\n\n# Title\n")
      file.close
    end
  end

  def odt_bytes
    @odt_bytes ||= begin
      io = StringIO.new(+'')
      io.binmode
      Zip::OutputStream.write_buffer(io) do |zip|
        zip.put_next_entry('mimetype')
        zip.write 'application/vnd.oasis.opendocument.text'
        zip.put_next_entry('content.xml')
        zip.write <<~XML
          <?xml version="1.0" encoding="UTF-8"?>
          <office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
            <office:body><office:text><text:h text:outline-level="1">Heading</text:h><text:p>Hello world.</text:p></office:text></office:body>
          </office:document-content>
        XML
      end
      io.string
    end
  end

  after { Ceradoc::Hooks.clear_all }

  describe 'enclosed operating state (no setup, no publish)' do
    it 'converts between text formats through the native byte path' do
      expect(in_ractor(:native_convert, markdown)).to eq(Ceradoc.convert(markdown, from: :markdown, to: :asciidoc))
    end

    it 'produces identical native output across parallel Ractors' do
      reference = Ceradoc.convert(markdown, from: :markdown, to: :asciidoc)
      results = Array.new(4) { in_ractor(:native_convert, markdown) }

      expect(results).to all(eq(reference))
    end

    it 'detects formats from extensions' do
      expect(in_ractor(:detect, 'notes.cham.md')).to eq('cham')
      expect(in_ractor(:detect, 'README.adoc')).to eq('asciidoc')
    end

    it 'registers and runs hooks inside the Ractor' do
      expect(in_ractor(:hooks, markdown)).to eq('# Hooked Title')
    end

    it 'does not leak main-Ractor hooks into a worker' do
      Ceradoc::Hooks.register(:before_parse, name: 'main-only') { |content, **| content.sub('Title', 'Main Title') }

      expect(Ceradoc.context.hooks.list.size).to eq(1)
      expect(in_ractor(:hooks, markdown)).to eq('# Hooked Title')
    end

    it 'configures inside the Ractor' do
      expect(in_ractor(:config)).to eq('adoc')
      expect(Ceradoc.config.output.default_format).to eq(:html)
    end

    it 'registers a format inside the Ractor' do
      expect(in_ractor(:register_format)).to eq('true/probe/true')
      expect(Ceradoc.registered_formats).not_to include(:probe)
    end

    it 'gives an explicitly held Context its own hooks, formats and output' do
      expect(in_ractor(:context, markdown)).to eq('# Context Title|# Title|true')
    end

    it 'shares the default Context and Ractor-local caches across fibers in one Ractor' do
      expect(in_ractor(:fiber_state)).to eq([1, 1])
    end

    it 'keeps global read-only tables shareable' do
      expect(Ractor.shareable?(Ceradoc::FormatCatalog::FORMAT_LOADERS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::CoreModel::TYPE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Markdown::Serialization::TYPE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Markdown::Lint::RULES)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Mirror::Node::TYPE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Mirror::Mark::TYPE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Mirror::ReverseBuilder::FILE_TO_CLASS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Reference::Materializer::Registry::GLOBAL_BUILTINS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Docx::RactorCompat::ZIP_BUILTIN_DECOMPRESSORS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Native::LayerCatalog::LAYER_LOADERS)).to be(true)
      expect(Ractor.shareable?(Ceradoc::Native::LayerCatalog::BUILTIN)).to be(true)
    end

    it 'reports HTML rendering as a main-Ractor operation' do
      expect(in_ractor(:html, asciidoc)).to include('serialize to HTML from the main Ractor')
    end

    it 'reports DOCX save-to-file as a main-Ractor operation' do
      expect(in_ractor(:save_docx, markdown)).to include('lutaml/lutaml#1927')
    end

    it 'reports Markdown schema generation as a main-Ractor operation' do
      expect(in_ractor(:schema_generated)).to include('lutaml/lutaml#1927')
    end
  end

  describe 'batch conversion (#674)' do
    it 'runs convert_all inside a non-main Ractor with the main Ractor\'s results' do
      # Ruby 3.3 refuses autoload from a non-main Ractor: load the batch
      # tree here so the worker never has to.
      Ceradoc::Batch::Worker.name
      texts = Array.new(20) { |i| "# Title #{i}\n\nHello *world*.\n\n- a\n- b\n" }
      reference = texts.map { |text| Ceradoc.convert(text, from: :markdown, to: :asciidoc) }

      execution, oks, outputs = JSON.parse(in_ractor(:batch_convert_all, texts))

      expect(execution).to eq('sequential') # a non-main Ractor is itself a worker: no nested pool
      expect(oks).to all(be(true))
      expect(outputs).to eq(reference)
    end
  end

  describe 'model materialization' do
    it 'parses every text format in a worker like the main Ractor' do
      worker = in_ractor(:parse_all, texts)

      texts.each do |format, text|
        expect(JSON.parse(worker[format])).to eq(JSON.parse(Ceradoc.parse(text, format: format).to_json))
      end
    end

    it 'materializes concrete format-model classes in a worker' do
      expect(in_ractor(:parse_models, :markdown, markdown))
        .to eq(Ceradoc::Markdown.parse(markdown).blocks.map { |block| block.class.name })
      expect(in_ractor(:parse_models, :asciidoc, asciidoc))
        .to eq(Ceradoc::AsciiDoc.parse(asciidoc).class.name)
      expect(JSON.parse(in_ractor(:parse_models, :cham, cham)))
        .to eq(JSON.parse(Ceradoc::Cham.parse(cham).to_json))
      expect(JSON.parse(in_ractor(:parse_models, :latex, latex)))
        .to eq(JSON.parse(Ceradoc::Latex.parse(latex).to_json))
    end

    it 'reads the sealed materialization layers and materializes wire JSON in a worker' do
      core_wire = Ceradoc.parse(asciidoc, format: :asciidoc).to_json
      adoc_wire = Ceradoc::AsciiDoc.parse(asciidoc).to_json

      expect(in_ractor(:native_layers)).to eq(%w[adoc md core latex selagraph rst])
      expect(in_ractor(:native_materialize, 'core', core_wire))
        .to eq(Ceradoc::Native::Materializer.from_json('core', core_wire).to_json)
      expect(in_ractor(:native_materialize, 'adoc', adoc_wire))
        .to eq(Ceradoc::Native::Materializer.from_json('adoc', adoc_wire).to_json)
    end

    it 'serializes to Markdown, AsciiDoc and Mirror JSON in a worker' do
      worker = in_ractor(:serialize_all, markdown)
      core = Ceradoc.parse(markdown, format: :markdown)

      expect(worker[:markdown]).to eq(Ceradoc.serialize(core, to: :markdown))
      expect(worker[:asciidoc]).to eq(Ceradoc.serialize(core, to: :asciidoc))
      expect(worker[:mirror_json]).to eq(Ceradoc.serialize(core, to: :mirror_json))
    end

    it 'runs lint inside a non-main Ractor like the main Ractor' do
      expect(in_ractor(:lint, lint_file.path)).to eq(Ceradoc::Lint.run(lint_file.path, format: :markdown).map(&:code))
    end

    it 'parses HTML in a worker like the main Ractor' do
      html = '<h1>Title</h1><p>Hello <strong>world</strong>.</p>'

      expect(in_ractor(:parse, :html, html, {})).to eq(Ceradoc.parse(html, format: :html).to_json)
      expect(in_ractor(:parse, :html, html, { html_version: :html5 }))
        .to eq(Ceradoc.parse(html, format: :html, html_version: :html5).to_json)
    end

    it 'parses ODT in a worker like the main Ractor' do
      expect(in_ractor(:parse_odt, odt_bytes)).to eq(Ceradoc.parse(odt_bytes, format: :odt).to_json)
    end

    it 'parses DOCX in a worker like the main Ractor' do
      Tempfile.create(['ractor-docx', '.docx']) do |file|
        Ceradoc::Docx.serialize(Ceradoc.parse(markdown, format: :markdown), output_path: file.path)
        file.close

        expect(in_ractor(:parse_docx, file.path)).to eq(Ceradoc.parse(file.path, format: :docx).to_json)
      end
    end

    it 'builds a DOCX model in a worker' do
      expected = Ceradoc.serialize(Ceradoc.parse(markdown, format: :markdown), to: :docx).class.name

      expect(in_ractor(:serialize_docx, markdown)).to eq(expected)
    end

    it 'serializes to every OSCAL output format in a worker' do
      core = Ceradoc.parse(markdown, format: :markdown)

      %i[yaml json xml].each do |output_format|
        expected = Ceradoc.serialize(
          core, to: :oscal, format: output_format,
                uuid: '11111111-1111-5111-8111-111111111111'
        )
        expect(in_ractor(:serialize_oscal, output_format, markdown)).to eq(expected)
      end
    end

    it 'round-trips Mirror JSON through CoreModel in a worker' do
      core = Ceradoc.parse(markdown, format: :markdown)
      json = Ceradoc::Mirror.to_json(core)
      expected = Ceradoc::Mirror::MirrorToCoreModel.new
                                                   .call(Ceradoc::Mirror.from_hash(JSON.parse(json)))
                                                   .to_json

      expect(in_ractor(:mirror_roundtrip, json)).to eq(expected)
    end

    it 'resolves includes in a worker' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'child.md'), "# Child\n\nBody.\n")
        text = "include::child.md[]\n"
        expected = Ceradoc.resolve_includes(
          Ceradoc.parse(text, format: :markdown), base_dir: dir
        ).to_json

        expect(in_ractor(:resolve_includes, dir)).to eq(expected)
      end
    end

    it 'materializes references in a worker' do
      text = "= Title\n\nSee <<sec>>.\n\n[[sec]]\n== Section\n\nText.\n"
      core = Ceradoc.parse(text, format: :asciidoc)
      catalog = Ceradoc::Reference::Catalog::Local.from_doc(core)
      presentation = Ceradoc::Reference::Presentation::SingleDocument.new
      expected = Ceradoc.resolve_references(
        core, catalog: catalog, presentation: presentation,
              materialize: true, format: :html
      ).to_json

      expect(in_ractor(:resolve_references, text)).to eq(expected)
    end

    it 'keeps runtime builder registration inside the Ractor' do
      expect(in_ractor(:register_mirror_builder)).to be(true)
      expect(Ceradoc::Mirror::ReverseBuilder.lookup('ractor_probe_type')).to be_nil
    end

    it 'keeps runtime admonition-style registration inside the Ractor' do
      expect(in_ractor(:register_admonition)).to eq('true/true')
      expect(Ceradoc::AsciiDoc::Transform::ElementTransformers::AdmonitionStyles.admonition?('ractor_probe'))
        .to be(false)
    end
  end

  describe 'Selagraph evaluation' do
    let(:selagraph) do
      <<~SEL
        mode: interpretive

        module iso-standard {
          type clause extends section { requires: title, allows: [paragraph, list] }
        }

        use iso-standard

        [[scope]]
        ~~ Scope
        type: iso-standard.clause

        There are { count(sections[type ~= "*.clause"]) } clauses.

        rule toc {
          for s in sections where type ~= "*.clause" { entry(s.title, s.id) }
        }

        assert count(sections[type ~= "*.clause"]) > 0
      SEL
    end

    def selagraph_summary(result)
      [result.mode,
       Ceradoc::Selagraph::Serializer.serialize(result.document),
       result.diagnostics.map(&:to_s).join('|'),
       result.assertions.map { |assertion| assertion.passed? ? 'pass' : 'fail' }.join(',')].join("\n--\n")
    end

    it 'evaluates an interpretive document in a worker like the main Ractor' do
      expected = selagraph_summary(Ceradoc::Selagraph.evaluate(selagraph))

      expect(in_ractor(:selagraph_evaluate, selagraph)).to eq(expected)
    end

    it 'keeps the Selagraph tables shareable' do
      expect(Ractor.shareable?(Ceradoc::Selagraph::Model::TYPE_TO_CLASS)).to be(true)
      expect(in_ractor(:selagraph_tables, selagraph)).to eq('true/true/true')
    end
  end
end
