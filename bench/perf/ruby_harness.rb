# frozen_string_literal: true

# Ruby lanes of the public performance ledger (#673).
#
#   bundle exec ruby bench/perf/ruby_harness.rb \
#     --corpus tmp/perf-corpus --runtime ruby-native \
#     --out tmp/perf-results/ruby-native.json
#
#   CERADOC_NATIVE=0 bundle exec ruby bench/perf/ruby_harness.rb \
#     --corpus tmp/perf-corpus --runtime ruby-pure \
#     --out tmp/perf-results/ruby-pure.json
#
# Measures parse, parse->CoreModel, serialize, full convert (cross-format)
# and convert->HTML over the three corpora of each native-lane input format,
# and writes a JSON fragment merged by bench/perf/merge.rb.

require 'ceradoc'
require 'ceradoc/asciidoc'
require 'ceradoc/markdown'
require 'ceradoc/html'
require_relative 'harness_lib'

module Perf
  module RubyHarness
    module_function

    def main(argv)
      opts = Perf.parse_options(argv, runtime: 'ruby-native')
      corpus_dir = opts[:corpus] or raise ArgumentError, '--corpus is required'
      out = opts[:out] or raise ArgumentError, '--out is required'
      runtime = opts[:runtime]
      pure = runtime == 'ruby-pure' || ENV['CERADOC_NATIVE'] == '0'

      manifest = Perf.read_manifest(corpus_dir)
      results = []
      errors = []

      Perf::FORMATS.each do |format|
        Perf::CORPORA.each do |corpus|
          docs = Perf.documents(corpus_dir, format, corpus)
          items = Perf.items(docs)
          # The parse stages are lane-independent: no pure-Ruby parser exists
          # (#543), so neither of them takes the lane flag.
          measure_parse(format, corpus, items, results, errors)
          measure_parse_to_core(format, corpus, items, results, errors)
          measure_serialize(format, corpus, items, results, errors, pure:)
          measure_convert(format, corpus, items, results, errors, pure:)
          measure_convert_html(format, corpus, items, results, errors, pure:)
        end
      end

      fragment = {
        'schema' => 1,
        'kind' => 'runtime',
        'runtime' => runtime,
        'runtime_version' => RUBY_VERSION,
        'platform' => RUBY_PLATFORM,
        'gem_version' => Ceradoc::VERSION,
        'engine' => { 'rev' => Perf.engine_rev, 'binding' => binding_name(pure) },
        'environment' => Perf.environment.merge('ruby' => RUBY_VERSION),
        'corpus' => {
          'manifest_sha256' => manifest['manifest_sha256'],
          'commit' => manifest['commit']
        },
        'calibration' => Perf.calibrate,
        'notes' => notes(pure),
        'results' => results,
        'errors' => errors
      }
      Perf.write_json(out, fragment)
      puts "#{runtime}: #{results.size} measurements, #{errors.size} document errors -> #{out}"
    end

    def binding_name(pure)
      return 'pure-Ruby lane (CERADOC_NATIVE=0)' if pure

      Ceradoc::Native.available? ? 'ceradoc_native (magnus)' : 'native extension unavailable'
    end

    def notes(pure)
      return [] unless pure

      [
        'pure-Ruby lane: CERADOC_NATIVE=0. Parse stages still run through the ' \
        'native engine: the Ruby parsers were removed in #543, so no pure-Ruby ' \
        'parse path exists.',
        'serialize/convert use the pure-Ruby serializers. Ceradoc::Markdown.serialize ' \
        'routes through the native serializer and has no CERADOC_NATIVE=0 gate, so ' \
        'this lane calls Ceradoc::Markdown::Serializer.call(FromCoreModel.transform(core)) ' \
        'directly.',
        'convert->HTML runs the Ruby HTML renderer in both lanes: the native ' \
        'converters cover AsciiDoc/Markdown cross-format only.'
      ]
    end

    def measure_parse(format, corpus, items, results, errors)
      measured, errs = Perf.measure(items:) { |text| parse(format, text) }
      results << Perf.result(format, corpus, 'parse', measured)
      errors.concat(errs)
    end

    def measure_parse_to_core(format, corpus, items, results, errors)
      measured, errs = Perf.measure(items:) { |text| parse_to_core(format, text) }
      results << Perf.result(format, corpus, 'parse_to_core', measured)
      errors.concat(errs)
    end

    def measure_serialize(format, corpus, items, results, errors, pure:)
      cores, prep_errors = Perf.accept(items) { |text| parse_to_core(format, text) }
      errors.concat(prep_errors)
      ser_items = cores.map { |item| item.merge(payload: item[:output]) }
      measured, errs = Perf.measure(items: ser_items, digest: true) do |core|
        serialize(format, core, pure:)
      end
      results << Perf.result(format, corpus, 'serialize', measured)
      errors.concat(errs)
    end

    def measure_convert(format, corpus, items, results, errors, pure:)
      measured, errs = Perf.measure(items:, digest: true) { |text| convert(format, text, pure:) }
      results << Perf.result(format, corpus, 'convert', measured)
      errors.concat(errs)
    end

    def measure_convert_html(format, corpus, items, results, errors, pure:)
      measured, errs = Perf.measure(items:, digest: true) { |text| convert_html(format, text) }
      results << Perf.result(format, corpus, 'convert_html', measured, note: html_note(pure))
      errors.concat(errs)
    end

    def html_note(pure)
      'Ruby HTML renderer (same in both lanes)' if pure
    end

    def parse(format, text)
      case format
      when 'asciidoc' then Ceradoc::AsciiDoc.parse(text)
      else Ceradoc::Markdown.parse(text)
      end
    end

    def parse_to_core(format, text)
      case format
      when 'asciidoc' then Ceradoc::AsciiDoc.parse_to_core(text)
      else Ceradoc::Markdown.parse_to_core(text)
      end
    end

    def serialize(format, core, pure:)
      case format.to_s
      when 'asciidoc'
        Ceradoc::AsciiDoc.serialize(core)
      else
        pure ? pure_markdown_serialize(core) : Ceradoc::Markdown.serialize(core)
      end
    end

    def pure_markdown_serialize(core)
      Ceradoc::Markdown::Serializer.call(
        Ceradoc::Markdown::Transform::FromCoreModel.transform(core)
      )
    end

    def convert(format, text, pure:)
      target = format == 'asciidoc' ? :markdown : :asciidoc
      return Ceradoc.convert(text, from: format.to_sym, to: target) unless pure

      source = format == 'asciidoc' ? :asciidoc : :markdown
      serialize(target, parse_to_core(source.to_s, text), pure: true)
    end

    def convert_html(format, text)
      Ceradoc.convert(text, from: format.to_sym, to: :html)
    end
  end
end

Perf::RubyHarness.main(ARGV) if $PROGRAM_NAME == __FILE__
