# frozen_string_literal: true

# Regression-budget gate for the public performance ledger (#673).
#
#   bundle exec ruby bench/perf/budget.rb \
#     --baseline docs/_data/performance/current.json \
#     --current tmp/performance/current.json \
#     --budgets docs/_data/performance/budgets.json
#
# Exits 1 when a gated convert throughput regressed beyond its budget,
# naming the runtime, format, corpus and the delta.

require 'json'
require 'ceradoc/performance_regression'
require_relative 'harness_lib'

module Perf
  module BudgetGate
    module_function

    def main(argv)
      opts = Perf.parse_options(argv)
      baseline_path = opts[:baseline] or raise ArgumentError, '--baseline is required'
      current_path = opts[:current] or raise ArgumentError, '--current is required'
      budgets_path = opts[:budgets] or raise ArgumentError, '--budgets is required'

      ledger_class = Ceradoc::PerformanceRegression::Ledger
      budgets = JSON.parse(File.read(budgets_path))

      unless File.exist?(baseline_path)
        puts "seed: no baseline ledger at #{baseline_path}; nothing to compare against yet"
        return
      end

      baseline = ledger_class.load(baseline_path)
      current = ledger_class.load(current_path)
      evaluated = ledger_class.evaluate(baseline:, current:, budgets:)

      puts "Budget gate: #{evaluated.size} gated entries, tolerance #{budgets['tolerance_pct']}%"
      evaluated.each do |budget|
        puts Kernel.format('  %-<status>10s %<runtime>s %<format>s/%<corpus>s %<stage>s: ' \
                           '%<current>s vs %<baseline>s baseline (%<delta>s%%)',
                           status: budget.status, runtime: budget.runtime, format: budget.format,
                           corpus: budget.corpus, stage: budget.stage,
                           current: ledger_class::Format.throughput(budget.current_bps),
                           baseline: ledger_class::Format.throughput(budget.calibrated_baseline_bps),
                           delta: budget.delta_pct.nil? ? '—' : budget.delta_pct)
      end

      regressions = evaluated.select(&:regressed?)
      if regressions.empty?
        puts 'PASS: all gated convert throughputs within budget'
      else
        puts
        puts "FAIL: #{regressions.size} convert throughput regression(s) beyond budget:"
        regressions.each { |budget| puts "  - #{budget.message}" }
        exit 1
      end
    end
  end
end

Perf::BudgetGate.main(ARGV) if $PROGRAM_NAME == __FILE__
