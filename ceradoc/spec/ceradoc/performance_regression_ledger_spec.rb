# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/performance_regression'

RSpec.describe Ceradoc::PerformanceRegression::Ledger do
  let(:budgets) do
    {
      'tolerance_pct' => 30,
      'gated_runtimes' => ['ruby-native'],
      'gated_formats' => ['asciidoc'],
      'gated_corpora' => ['fixtures'],
      'gated_stages' => ['convert'],
      'calibration_workload' => 'sha256_1mb_x20'
    }
  end

  def mb(value)
    value * 1_000_000
  end

  def ledger(throughput_bps, seconds: 1.0, workload: 'sha256_1mb_x20')
    {
      'calibration' => { 'workload' => workload, 'seconds' => seconds },
      'runtimes' => {
        'ruby-native' => {
          'results' => [
            { 'format' => 'asciidoc', 'corpus' => 'fixtures', 'stage' => 'convert',
              'throughput_bps' => throughput_bps }
          ]
        }
      }
    }
  end

  def evaluate(baseline:, current:, tolerance_pct: 30)
    described_class.evaluate(
      baseline:, current:,
      budgets: budgets.merge('tolerance_pct' => tolerance_pct)
    )
  end

  describe '.evaluate' do
    it 'seeds a budget when the baseline has no measurement' do
      budget = evaluate(baseline: { 'runtimes' => {} }, current: ledger(mb(1000))).first

      expect(budget.status).to eq('seed')
      expect(budget.seed?).to be(true)
      expect(budget.regressed?).to be(false)
      expect(budget.delta_pct).to be_nil
      expect(budget.calibrated_baseline_bps).to be_nil
    end

    it 'reports a missing measurement when the current ledger lacks the entry' do
      empty = { 'calibration' => { 'workload' => 'sha256_1mb_x20', 'seconds' => 1.0 },
                'runtimes' => { 'ruby-native' => { 'results' => [] } } }
      budget = evaluate(baseline: ledger(mb(1000)), current: empty).first

      expect(budget.status).to eq('missing')
      expect(budget.missing?).to be(true)
      expect(budget.regressed?).to be(false)
    end

    it 'is ok within the tolerance' do
      budget = evaluate(baseline: ledger(mb(1000)), current: ledger(mb(750))).first

      expect(budget.status).to eq('ok')
      expect(budget.delta_pct).to eq(-25.0)
      expect(budget.regressed?).to be(false)
    end

    it 'flags a regression naming the format, corpus, stage and delta' do
      budget = evaluate(baseline: ledger(mb(1000)), current: ledger(mb(400))).first

      expect(budget.status).to eq('REGRESSED')
      expect(budget.regressed?).to be(true)
      expect(budget.delta_pct).to eq(-60.0)
      expect(budget.message).to include('ruby-native asciidoc/fixtures convert')
      expect(budget.message).to include('400.00 MB/s')
      expect(budget.message).to include('1000.00 MB/s')
      expect(budget.message).to include('-60.0%')
      expect(budget.message).to include('budget allows -30%')
    end

    it 'scales the baseline down for a slower runner' do
      budget = evaluate(baseline: ledger(mb(1000), seconds: 1.0),
                        current: ledger(mb(600), seconds: 2.0)).first

      expect(budget.calibrated_baseline_bps).to eq(mb(500).to_f)
      expect(budget.status).to eq('ok')
      expect(budget.delta_pct).to eq(20.0)
    end

    it 'scales the baseline up for a faster runner' do
      budget = evaluate(baseline: ledger(mb(1000), seconds: 1.0),
                        current: ledger(mb(1300), seconds: 0.5)).first

      expect(budget.calibrated_baseline_bps).to eq(mb(2000).to_f)
      expect(budget.status).to eq('REGRESSED')
      expect(budget.delta_pct).to eq(-35.0)
    end

    it 'ignores calibration from a different workload' do
      budget = evaluate(baseline: ledger(mb(1000), workload: 'other'),
                        current: ledger(mb(600), seconds: 2.0)).first

      expect(budget.calibrated_baseline_bps).to eq(mb(1000).to_f)
      expect(budget.status).to eq('REGRESSED')
    end
  end

  describe '.regressions' do
    it 'returns only the regressed budgets' do
      regressed = described_class.regressions(
        baseline: ledger(mb(1000)), current: ledger(mb(400)), budgets:
      )

      expect(regressed.map(&:status)).to eq(['REGRESSED'])
    end
  end

  describe '.gating_specs' do
    it 'expands the gated runtimes, formats, corpora and stages' do
      specs = described_class.gating_specs(budgets)

      expect(specs).to eq([%w[ruby-native asciidoc fixtures convert]])
    end

    it 'gates every format and corpus when those lists are omitted' do
      specs = described_class.gating_specs(budgets.except('gated_formats', 'gated_corpora'))

      expect(specs.map { |spec| spec[1..2] })
        .to eq([%w[asciidoc fixtures], %w[asciidoc vectors],
                %w[asciidoc synthetic-1mb], %w[markdown fixtures],
                %w[markdown vectors], %w[markdown synthetic-1mb]])
    end
  end

  describe '.results' do
    it 'flattens every runtime measurement into Results' do
      results = described_class.results(ledger(mb(1000)))

      expect(results.map(&:runtime)).to eq(['ruby-native'])
      expect(results.first.format).to eq('asciidoc')
      expect(results.first.throughput_bps).to eq(mb(1000))
    end
  end

  describe Ceradoc::PerformanceRegression::Ledger::Format do
    it 'formats bytes per second as MB/s' do
      expect(described_class.throughput(2_500_000)).to eq('2.50 MB/s')
      expect(described_class.throughput(nil)).to eq('—')
    end
  end
end
