# frozen_string_literal: true

# Comparator benchmarks of the public performance ledger (#673): Asciidoctor
# (AsciiDoc -> HTML), commonmarker (Markdown -> HTML) and Pandoc
# (AsciiDoc/Markdown/RST/LaTeX -> HTML), run over the same materialised
# corpus as the Ceradoc runtimes.
#
#   ruby bench/perf/comparators.rb --corpus tmp/perf-corpus \
#     --out tmp/perf-results/comparators.json
#
# Runs without a bundle (the comparator gems are installed by the workflow);
# a tool that is not installed is recorded as unavailable, not fatal.

require 'open3'
require_relative 'harness_lib'

module Perf
  module Comparators
    PANDOC_FORMATS = %w[asciidoc markdown rst latex].freeze
    PANDOC_READERS = {
      'asciidoc' => 'asciidoc',
      'markdown' => 'markdown',
      'rst' => 'rst',
      'latex' => 'latex'
    }.freeze

    module_function

    def main(argv)
      opts = Perf.parse_options(argv)
      corpus_dir = opts[:corpus] or raise ArgumentError, '--corpus is required'
      out = opts[:out] or raise ArgumentError, '--out is required'
      only = opts[:only]
      manifest = Perf.read_manifest(corpus_dir)

      entries = []
      unavailable = []
      errors = []

      run_asciidoctor(corpus_dir, manifest, entries, unavailable, errors) if want?(only, 'asciidoctor')
      run_commonmarker(corpus_dir, manifest, entries, unavailable, errors) if want?(only, 'commonmarker')
      run_pandoc(corpus_dir, manifest, entries, unavailable, errors) if want?(only, 'pandoc')

      fragment = {
        'schema' => 1,
        'kind' => 'comparators',
        'environment' => Perf.environment,
        'versions' => versions(entries),
        'comparators' => entries,
        'unavailable' => unavailable,
        'errors' => errors
      }
      Perf.write_json(out, fragment)
      puts "comparators: #{entries.size} measurements, #{unavailable.size} unavailable -> #{out}"
    end

    def want?(only, name)
      only.nil? || only.include?(name)
    end

    def versions(entries)
      entries.map { |e| [e['tool'], e['version']] }.uniq.to_h
    end

    def corpora_for(manifest, format)
      Perf::CORPORA.select { |corpus| manifest.dig('formats', format, corpus) }
    end

    def each_corpus(corpus_dir, manifest, formats)
      formats.each do |format|
        corpora_for(manifest, format).each do |corpus|
          yield format, corpus, Perf.documents(corpus_dir, format, corpus)
        end
      end
    end

    def add_entry(entries, tool, version, format, corpus, measured, output_format: 'html',
                  reader: nil)
      entry = {
        'tool' => tool,
        'version' => version,
        'input_format' => format,
        'output_format' => output_format,
        'corpus' => corpus
      }.merge(measured)
      entry['reader'] = reader if reader
      entries << entry
    end

    def run_asciidoctor(corpus_dir, manifest, entries, unavailable, errors)
      begin
        require 'asciidoctor'
      rescue LoadError => e
        unavailable << { 'tool' => 'asciidoctor', 'reason' => e.message.to_s[0, 200] }
        return
      end
      each_corpus(corpus_dir, manifest, %w[asciidoc]) do |format, corpus, docs|
        measured, errs = Perf.measure(items: Perf.items(docs), digest: true) do |text|
          Asciidoctor.convert(text, header_footer: false, safe: :secure)
        end
        errs.each do |err|
          errors << err.merge('tool' => 'asciidoctor', 'format' => format, 'corpus' => corpus)
        end
        add_entry(entries, 'asciidoctor', Asciidoctor::VERSION, format, corpus, measured)
      end
    end

    def run_commonmarker(corpus_dir, manifest, entries, unavailable, errors)
      begin
        require 'commonmarker'
      rescue LoadError => e
        unavailable << { 'tool' => 'commonmarker', 'reason' => e.message.to_s[0, 200] }
        return
      end
      each_corpus(corpus_dir, manifest, %w[markdown]) do |format, corpus, docs|
        measured, errs = Perf.measure(items: Perf.items(docs), digest: true) do |text|
          Commonmarker.to_html(text)
        end
        errs.each do |err|
          errors << err.merge('tool' => 'commonmarker', 'format' => format, 'corpus' => corpus)
        end
        add_entry(entries, 'commonmarker', Commonmarker::VERSION, format, corpus, measured)
      end
    end

    def pandoc_version
      out, status = Open3.capture2('pandoc', '--version')
      return nil unless status.success?

      out[/^pandoc(?:\.exe)?\s+([\d.]+)/, 1]
    rescue Errno::ENOENT
      nil
    end

    def run_pandoc(corpus_dir, manifest, entries, unavailable, errors)
      version = pandoc_version
      if version.nil?
        unavailable << { 'tool' => 'pandoc', 'reason' => 'pandoc executable not found' }
        return
      end
      each_corpus(corpus_dir, manifest, PANDOC_FORMATS) do |format, corpus, docs|
        # One Pandoc invocation per corpus over the concatenated documents:
        # per-document process startup would measure fork/exec, not Pandoc.
        text = docs.map { |doc| doc[:text] }.join("\n\n")
        reader = PANDOC_READERS.fetch(format)
        item = { name: "#{format}/#{corpus}", payload: text, bytes: docs.sum { |doc| doc[:bytes] } }
        measured, errs = Perf.measure(items: [item], digest: true) do |input|
          html, status = Open3.capture2('pandoc', '--from', reader, '--to', 'html', stdin_data: input)
          raise "pandoc failed (#{status.exitstatus})" unless status.success?

          html
        end
        errs.each { |e| errors << e.merge('tool' => 'pandoc', 'format' => format, 'corpus' => corpus) }
        measured['documents'] = docs.size
        add_entry(entries, 'pandoc', version, format, corpus, measured, reader: reader)
      end
    end
  end
end

Perf::Comparators.main(ARGV) if $PROGRAM_NAME == __FILE__
