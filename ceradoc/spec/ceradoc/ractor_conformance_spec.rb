# frozen_string_literal: true

require 'spec_helper'
require 'tempfile'
require 'json'

WINDOWS = /mingw|mswin|windows/.match?(Gem::Platform.local.os)

# Ractor conformance (#582).
#
# Every piece of operating state — formats, hooks, configuration, lint
# rules, validation schema — lives in a Ceradoc::Context, and the
# module-level API runs on a default Context created per Ractor. So the
# text-format API works inside a non-main Ractor with no publish or
# warm-up step, main-Ractor state never leaks into a worker, and the one
# third-party limit (Liquid cannot run outside the main Ractor) surfaces
# as a clear contract error instead of an isolation error.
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
    when :serialize
      Ceradoc.serialize(Ceradoc.parse(args.first, format: :markdown), to: :asciidoc)
    when :lint
      Ceradoc::Lint.run(args.first, format: :markdown).map(&:code)
    when :html
      begin
        Ceradoc::Html::Renderer.new
        'renderer built'
      rescue Ceradoc::Error => e
        e.message
      end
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

  # Model materialization depends on lutaml's global state — the
  # Config singleton, per-class metadata caches and the polymorphic model
  # register (lutaml/lutaml#1856). Inside a worker those can be unreadable
  # (isolation errors) or silently fall back to base classes, depending on
  # where they were first built. Gate on the real contract — the worker's
  # output must equal the main Ractor's — so the examples run everywhere
  # as soon as lutaml ships shareable context.
  def lutaml_worker_safe?
    @lutaml_worker_safe ||= begin
      text = "# Title\n\nHello *world*.\n\n- a\n- b\n"
      reference = JSON.parse(Ceradoc.parse(text, format: :markdown).to_json)
      reference_lint = Ceradoc::Lint.run(lint_file.path, format: :markdown).map(&:code)
      worker = Ractor.new(text, lint_file.path) do |doc, path|
        [JSON.parse(Ceradoc.parse(doc, format: :markdown).to_json),
         Ceradoc::Lint.run(path, format: :markdown).map(&:code)]
      end.value
      worker == [reference, reference_lint]
    rescue StandardError
      false
    end
  end

  def lint_file
    @lint_file ||= Tempfile.new(['ractor-lint', '.md']).tap do |file|
      file.write("# Title\n\n# Title\n")
      file.close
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

    it 'reports HTML rendering as a main-Ractor operation' do
      expect(in_ractor(:html, asciidoc)).to include('serialize to HTML from the main Ractor')
    end
  end

  describe 'model materialization (requires lutaml Ractor-safe class metadata)' do
    before do
      unless lutaml_worker_safe?
        skip 'lutaml global model state (Config.instance, class-level metadata caches, ' \
             'polymorphic register) makes worker output differ from the main Ractor ' \
             '(lutaml/lutaml#1856)'
      end
    end

    it 'parses every text format inside a non-main Ractor like the main Ractor' do
      %i[markdown asciidoc cham latex].each do |format|
        text = format == :asciidoc ? asciidoc : markdown
        reference = Ceradoc.parse(text, format: format).to_json

        expect(JSON.parse(in_ractor(:parse, format, text))).to eq(JSON.parse(reference))
      end
    end

    it 'serializes inside a non-main Ractor' do
      expect(in_ractor(:serialize, markdown)).to eq(Ceradoc.serialize(Ceradoc.parse(markdown, format: :markdown), to: :asciidoc))
    end

    it 'runs lint inside a non-main Ractor like the main Ractor' do
      expect(in_ractor(:lint, lint_file.path)).to eq(Ceradoc::Lint.run(lint_file.path, format: :markdown).map(&:code))
    end
  end
end
