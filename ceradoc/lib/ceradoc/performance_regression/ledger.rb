# frozen_string_literal: true

require 'json'

module Ceradoc
  module PerformanceRegression
    # The public performance ledger (docs/_references/performance.adoc and
    # docs/_data/performance/current.json): compares a freshly measured
    # ledger against the committed baseline and reports budget regressions.
    #
    # A budget is a per-(runtime, format, corpus, stage) minimum throughput,
    # expressed relative to the baseline after a calibration factor adjusts
    # for the runner the new measurement ran on (a slower runner takes longer
    # on a fixed workload, so its baseline expectation is scaled down).
    #
    # See docs/_data/performance/budgets.json for the gated entries.
    class Ledger
      # One measurement in the ledger.
      Result = Struct.new(:runtime, :format, :corpus, :stage, :throughput_bps,
                          :documents, :bytes, keyword_init: true)

      # The budget verdict for one gated (runtime, format, corpus, stage).
      Budget = Struct.new(:runtime, :format, :corpus, :stage, :baseline_bps,
                          :current_bps, :calibrated_baseline_bps, :allowed_pct,
                          keyword_init: true) do
        def seed?
          baseline_bps.nil?
        end

        def missing?
          !seed? && current_bps.nil?
        end

        def evaluated?
          !baseline_bps.nil? && !current_bps.nil?
        end

        def regressed?
          return false unless evaluated?
          return false unless calibrated_baseline_bps.to_f.positive?

          current_bps < calibrated_baseline_bps * (1 - (allowed_pct / 100.0))
        end

        def status
          return 'seed' if seed?
          return 'missing' if missing?

          regressed? ? 'REGRESSED' : 'ok'
        end

        # Percent change against the calibrated baseline; negative is slower.
        def delta_pct
          return nil unless evaluated?
          return 0.0 unless calibrated_baseline_bps.to_f.positive?

          (((current_bps / calibrated_baseline_bps) - 1.0) * 100).round(1)
        end

        def message
          "performance regression: #{runtime} #{format}/#{corpus} #{stage} " \
            "#{format_throughput(current_bps)} vs " \
            "#{format_throughput(calibrated_baseline_bps)} calibrated baseline " \
            "(#{delta_pct}%, budget allows -#{allowed_pct}%)"
        end

        private

        def format_throughput(value)
          Format.throughput(value)
        end
      end

      # Shared formatting so the page renderer and the gate agree.
      module Format
        module_function

        def throughput(bps)
          return '—' if bps.nil?

          Kernel.format('%.2f MB/s', bps / 1_000_000.0)
        end
      end

      class << self
        def load(path)
          JSON.parse(File.read(path))
        end

        # Every measurement in a ledger, flattened.
        def results(ledger)
          runtimes = ledger['runtimes'] || {}
          runtimes.flat_map do |name, data|
            Array(data['results']).map do |entry|
              Result.new(runtime: name, format: entry['format'], corpus: entry['corpus'],
                         stage: entry['stage'], throughput_bps: entry['throughput_bps'],
                         documents: entry['documents'], bytes: entry['bytes'])
            end
          end
        end

        # Evaluates every gated spec against the baseline. Returns Budgets
        # in the gating order; `status` is 'seed' when there is no baseline
        # measurement, 'missing' when the current run has no measurement.
        def evaluate(baseline:, current:, budgets:)
          allowed = budgets.fetch('tolerance_pct')
          baseline_index = index(results(baseline))
          current_index = index(results(current))
          factor = calibration_factor(baseline, current)

          gating_specs(budgets).map do |runtime, format, corpus, stage|
            base_bps = baseline_index[[runtime, format, corpus, stage]]&.throughput_bps
            cur_bps = current_index[[runtime, format, corpus, stage]]&.throughput_bps
            Budget.new(runtime:, format:, corpus:, stage:,
                       baseline_bps: base_bps, current_bps: cur_bps,
                       calibrated_baseline_bps: base_bps && (base_bps * factor),
                       allowed_pct: allowed)
          end
        end

        def regressions(baseline:, current:, budgets:)
          evaluate(baseline:, current:, budgets:).select(&:regressed?)
        end

        # The gated (runtime, format, corpus, stage) tuples from the budgets
        # data file.
        def gating_specs(budgets)
          runtimes = Array(budgets.fetch('gated_runtimes'))
          stages = Array(budgets.fetch('gated_stages'))
          formats = Array(budgets.fetch('gated_formats', %w[asciidoc markdown]))
          corpora = Array(budgets.fetch('gated_corpora', %w[fixtures vectors synthetic-1mb]))
          runtimes.product(formats, corpora, stages)
        end

        def index(results)
          results.to_h { |result| [[result.runtime, result.format, result.corpus, result.stage], result] }
        end

        # Runner-speed factor: a larger current calibration (a slower runner)
        # scales the baseline throughput down, so a slower runner does not
        # read as a regression. 1.0 when either side lacks the same workload.
        def calibration_factor(baseline, current)
          base_cal = baseline.dig('calibration', 'seconds')
          cur_cal = current.dig('calibration', 'seconds')
          return 1.0 unless base_cal.is_a?(Numeric) && cur_cal.is_a?(Numeric) && cur_cal.positive?
          return 1.0 if baseline.dig('calibration', 'workload') != current.dig('calibration', 'workload')

          base_cal / cur_cal
        end
      end
    end
  end
end
