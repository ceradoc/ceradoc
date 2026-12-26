# frozen_string_literal: true

# Merges the per-runtime and comparator fragments into the public performance
# ledger (#673).
#
#   bundle exec ruby bench/perf/merge.rb \
#     --fragments tmp/perf-results --corpus tmp/perf-corpus \
#     --baseline docs/_data/performance/current.json \
#     --budgets docs/_data/performance/budgets.json \
#     --out docs/_data/performance/current.json \
#     --history-dir docs/_data/performance/history
#
# The output is the committed ledger docs/_references/performance.adoc is
# rendered from (scripts/render_performance.rb).

require 'json'
require 'time'
require 'ceradoc/performance_regression'
require_relative 'harness_lib'

module Perf
  module Merge
    RUNTIME_ORDER = %w[ruby-native ruby-pure rust python typescript-wasm].freeze
    ENGINE_STAGES = %w[parse parse_to_core serialize convert].freeze
    TEXT_STAGES = %w[serialize convert convert_html].freeze
    DIVERGENCE_FACTOR = 2.0

    module_function

    def main(argv)
      opts = Perf.parse_options(argv)
      fragments_dir = opts[:fragments] or raise ArgumentError, '--fragments is required'
      corpus_dir = opts[:corpus] or raise ArgumentError, '--corpus is required'
      out = opts[:out] or raise ArgumentError, '--out is required'
      generated_at = opts[:generated_at] || Time.now.utc.iso8601

      manifest = Perf.read_manifest(corpus_dir)
      fragments = load_fragments(fragments_dir)
      runtime_fragments = fragments.select { |f| f['kind'] == 'runtime' }
      raise "no runtime fragments in #{fragments_dir}" if runtime_fragments.empty?

      ledger = build(manifest:, runtime_fragments:, fragments:, generated_at:)
      ledger['budgets'] = budgets_block(ledger, opts)
      ledger['findings'] = findings(ledger, runtime_fragments)

      Perf.write_json(out, ledger)
      if opts[:history_dir]
        date = generated_at[0, 10]
        Perf.write_json(File.join(opts[:history_dir], "#{date}.json"), ledger)
      end
      puts "ledger: #{ledger['runtimes'].size} runtimes, #{ledger['comparators'].size} comparator " \
           "measurements, #{ledger['findings'].size} findings -> #{out}"
    end

    def load_fragments(dir)
      Dir[File.join(dir, '*.json')].filter_map do |path|
        data = JSON.parse(File.read(path))
        data if %w[runtime comparators].include?(data['kind'])
      end
    end

    def build(manifest:, runtime_fragments:, fragments:, generated_at:)
      ordered = runtime_fragments.sort_by do |f|
        RUNTIME_ORDER.index(f['runtime']) || RUNTIME_ORDER.size
      end
      runtimes = ordered.to_h do |fragment|
        name = fragment['runtime']
        [name, {
          'version' => fragment['runtime_version'],
          'platform' => fragment['platform'],
          'engine' => fragment['engine'],
          'binding' => fragment.dig('engine', 'binding'),
          'notes' => fragment['notes'] || [],
          'unavailable_stages' => fragment['unavailable_stages'] || [],
          'results' => fragment['results'] || [],
          'errors' => fragment['errors'] || []
        }]
      end

      comparator_fragments = fragments.select { |f| f['kind'] == 'comparators' }
      comparators = comparator_fragments.flat_map { |f| f['comparators'] || [] }
      comparator_unavailable = comparator_fragments.flat_map { |f| f['unavailable'] || [] }

      errors = runtime_fragments.flat_map do |fragment|
        Array(fragment['errors']).map do |entry|
          entry.merge('runtime' => fragment['runtime'])
        end
      end
      comparator_fragments.each do |fragment|
        Array(fragment['errors']).each { |entry| errors << entry.merge('runtime' => 'comparator') }
      end

      {
        'schema' => 1,
        'generated_at' => generated_at,
        'corpus_commit' => manifest['commit'],
        'corpus' => {
          'manifest_sha256' => manifest['manifest_sha256'],
          'formats' => strip_names(manifest['formats'] || {})
        },
        'environment' => environment(runtime_fragments, comparator_fragments),
        'calibration' => calibration(runtime_fragments),
        'runtimes' => runtimes,
        'comparators' => comparators,
        'comparator_unavailable' => comparator_unavailable,
        'errors' => errors
      }
    end

    def strip_names(formats)
      formats.transform_values do |corpora|
        corpora.transform_values { |entry| entry.except('names') }
      end
    end

    def environment(runtime_fragments, comparator_fragments)
      primary = runtime_fragments.find { |f| f['runtime'] == 'ruby-native' } || runtime_fragments.first
      ruby_fragment = runtime_fragments.find { |f| f['runtime'] == 'ruby-native' }
      env = {
        'runner' => primary.dig('environment', 'runner'),
        'os' => primary.dig('environment', 'os'),
        'cpu' => primary.dig('environment', 'cpu'),
        'ruby' => primary.dig('environment', 'ruby'),
        'gem_version' => ruby_fragment&.dig('gem_version'),
        'engine_rev' => ruby_fragment&.dig('engine', 'rev')
      }
      runtime_fragments.each do |fragment|
        case fragment['runtime']
        when 'rust'
          env['rust'] = fragment['runtime_version']
          env['engine_rev'] ||= fragment.dig('engine', 'rev')
        when 'python'
          env['python'] = fragment.dig('environment', 'python') || fragment['runtime_version']
        when 'typescript-wasm'
          env['node'] = fragment.dig('environment', 'node') || fragment['runtime_version']
        end
      end
      env['comparators'] = comparator_fragments.flat_map { |f| (f['versions'] || {}).to_a }.to_h
      env.compact
    end

    def calibration(runtime_fragments)
      primary = runtime_fragments.find { |f| f['runtime'] == 'ruby-native' } || runtime_fragments.first
      primary['calibration']
    end

    def budgets_block(ledger, opts)
      budgets_path = opts[:budgets]
      return { 'tolerance_pct' => nil, 'entries' => [] } unless budgets_path && File.exist?(budgets_path)

      budgets = JSON.parse(File.read(budgets_path))
      ledger_class = Ceradoc::PerformanceRegression::Ledger
      baseline_path = opts[:baseline]
      baseline = if baseline_path && File.exist?(baseline_path)
                   ledger_class.load(baseline_path)
                 else
                   { 'runtimes' => {}, 'calibration' => {} }
                 end

      evaluated = ledger_class.evaluate(baseline:, current: ledger, budgets:)
      {
        'tolerance_pct' => budgets['tolerance_pct'],
        'workload' => budgets['calibration_workload'],
        'baseline_file' => 'docs/_data/performance/current.json',
        'baseline_generated_at' => baseline['generated_at'],
        'entries' => evaluated.map do |budget|
          {
            'runtime' => budget.runtime,
            'format' => budget.format,
            'corpus' => budget.corpus,
            'stage' => budget.stage,
            'baseline_bps' => budget.baseline_bps&.round(1),
            'current_bps' => budget.current_bps&.round(1),
            'calibrated_baseline_bps' => budget.calibrated_baseline_bps&.round(1),
            'delta_pct' => budget.delta_pct,
            'allowed_pct' => budget.allowed_pct,
            'status' => budget.status
          }
        end
      }
    end

    def findings(ledger, runtime_fragments)
      list = []
      list.concat(corpus_findings(ledger, runtime_fragments))
      list.concat(divergence_findings(ledger))
      list.concat(output_mismatch_findings(ledger))
      list.concat(error_findings(ledger))
      list
    end

    def corpus_findings(ledger, runtime_fragments)
      expected = ledger.dig('corpus', 'manifest_sha256')
      expected_commit = ledger['corpus_commit']
      runtime_fragments.filter_map do |fragment|
        name = fragment['runtime']
        sha = fragment.dig('corpus', 'manifest_sha256')
        commit = fragment.dig('corpus', 'commit')
        next if sha == expected && commit == expected_commit

        { 'kind' => 'corpus-divergence', 'runtime' => name,
          'message' => "#{name} measured a different corpus " \
                       "(manifest #{sha.to_s[0, 12]} vs #{expected.to_s[0, 12]}, " \
                       "commit #{commit.to_s[0, 12]} vs #{expected_commit.to_s[0, 12]})" }
      end
    end

    def divergence_findings(ledger)
      ruby = index_results(ledger, 'ruby-native')
      rust = index_results(ledger, 'rust')
      keys = (ruby.keys & rust.keys).select { |key| ENGINE_STAGES.include?(key[3]) }
      keys.filter_map do |key|
        ruby_bps = ruby[key]
        rust_bps = rust[key]
        next unless ruby_bps.positive? && rust_bps.positive?

        ratio = ruby_bps / rust_bps
        next unless ratio >= DIVERGENCE_FACTOR || ratio <= (1.0 / DIVERGENCE_FACTOR)

        format, corpus, stage = key
        {
          'kind' => 'runtime-divergence',
          'runtime_a' => 'ruby-native',
          'runtime_b' => 'rust',
          'format' => format,
          'corpus' => corpus,
          'stage' => stage,
          'ruby_bps' => ruby_bps.round(1),
          'rust_bps' => rust_bps.round(1),
          'ratio' => ratio.round(2),
          'message' => "#{format}/#{corpus} #{stage}: ruby-native is " \
                       "#{ratio.round(2)}x the Rust core's throughput " \
                       "(#{format_mbps(ruby_bps)} vs #{format_mbps(rust_bps)})"
        }
      end
    end

    def output_mismatch_findings(ledger)
      mismatches = []
      results = ledger['runtimes'].flat_map do |name, data|
        Array(data['results']).map { |entry| [name, entry] }
      end
      results.group_by { |_name, entry| [entry['format'], entry['corpus'], entry['stage']] }
             .each do |key, pairs|
        format, corpus, stage = key
        next unless TEXT_STAGES.include?(stage)

        by_sha = pairs.select { |_n, e| e['output_sha256'] }.group_by { |_n, e| e['output_sha256'] }
        next unless by_sha.size > 1

        mismatches << {
          'kind' => 'output-mismatch',
          'format' => format,
          'corpus' => corpus,
          'stage' => stage,
          'runtimes' => by_sha.transform_values { |list| list.map(&:first).sort },
          'message' => "#{format}/#{corpus} #{stage}: runtimes produced different output " \
                       "(#{by_sha.keys.map { |sha| sha[0, 8] }.sort.join(', ')})"
        }
      end
      mismatches
    end

    def error_findings(ledger)
      groups = ledger['errors'].group_by { |e| [e['runtime'], e['format'], e['corpus'], e['stage']] }
      groups.map do |key, list|
        runtime, format, corpus, stage = key
        {
          'kind' => 'document-errors',
          'runtime' => runtime,
          'format' => format,
          'corpus' => corpus,
          'stage' => stage,
          'count' => list.size,
          'message' => "#{runtime} #{format}/#{corpus} #{stage}: #{list.size} document error(s) " \
                       "(first: #{list.first['document']} — #{list.first['error']})"
        }
      end
    end

    def index_results(ledger, runtime)
      data = ledger.dig('runtimes', runtime, 'results') || []
      data.to_h { |entry| [[entry['format'], entry['corpus'], entry['stage']], entry['throughput_bps'].to_f] }
    end

    def format_mbps(bps)
      Kernel.format('%.2f MB/s', bps / 1_000_000.0)
    end
  end
end

Perf::Merge.main(ARGV) if $PROGRAM_NAME == __FILE__
