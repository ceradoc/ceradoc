#!/usr/bin/env ruby
# frozen_string_literal: true

# Renders docs/_references/performance.adoc from the committed ledger data
# (docs/_data/performance/current.json). The page is generated, never edited:
# every number and every environment line comes from the data file, so the
# page and the data cannot drift.
#
#   ruby scripts/render_performance.rb \
#     --data docs/_data/performance/current.json \
#     --out docs/_references/performance.adoc
#
#   ruby scripts/render_performance.rb --data ... --out ... --check
#     exits 1 when the committed page does not match the rendered output
#
# Standard library only, so the docs workflow can run it without the bundle.

require 'json'

module RenderPerformance
  RUNTIME_ORDER = %w[ruby-native ruby-pure rust python typescript-wasm].freeze
  STAGE_ORDER = %w[parse parse_to_core serialize convert convert_html].freeze
  FORMATS = %w[asciidoc markdown].freeze
  CORPORA = %w[fixtures vectors synthetic-1mb].freeze

  RUNTIME_LABELS = {
    'ruby-native' => 'Ruby (native)',
    'ruby-pure' => 'Ruby (pure)',
    'rust' => 'Rust',
    'python' => 'Python',
    'typescript-wasm' => 'TypeScript/WASM (Node)'
  }.freeze

  STAGE_LABELS = {
    'parse' => 'parse',
    'parse_to_core' => 'parse → CoreModel',
    'serialize' => 'serialize',
    'convert' => 'convert (cross-format)',
    'convert_html' => 'convert → HTML'
  }.freeze

  CONVERT_LABELS = {
    'asciidoc' => 'convert → Markdown',
    'markdown' => 'convert → AsciiDoc'
  }.freeze

  REPRO_RUBY = 'bundle exec ruby bench/perf/ruby_harness.rb --corpus tmp/perf-corpus ' \
               '--runtime ruby-native --out tmp/perf-results/ruby-native.json; ' \
               'CERADOC_NATIVE=0 bundle exec ruby bench/perf/ruby_harness.rb ' \
               '--corpus tmp/perf-corpus --runtime ruby-pure --out tmp/perf-results/ruby-pure.json'
  REPRO_RUST = 'cargo run --release --locked --manifest-path bench/perf/rust/Cargo.toml -- ' \
               '--corpus tmp/perf-corpus --out tmp/perf-results/rust.json'
  REPRO_PYTHON = 'python bench/perf/python/harness.py --corpus tmp/perf-corpus ' \
                 '--out tmp/perf-results/python.json'
  REPRO_NODE = 'node bench/perf/node/harness.mjs --corpus tmp/perf-corpus ' \
               '--wasm tmp/ceradoc-ts/pkg --out tmp/perf-results/typescript-wasm.json'
  REPRO_COMPARATORS = 'ruby bench/perf/comparators.rb --corpus tmp/perf-corpus ' \
                      '--out tmp/perf-results/comparators.json'
  REPRO_CORPUS = 'ruby bench/perf/corpus.rb --out tmp/perf-corpus'

  module_function

  def main(argv)
    opts = parse_args(argv)
    data_path = opts[:data] or raise ArgumentError, '--data is required'
    out_path = opts[:out] or raise ArgumentError, '--out is required'

    ledger = read_ledger(data_path)
    write_or_check(render(ledger), data_path:, out_path:, check: opts[:check])
  end

  # The ledger data is committed, never produced as a side effect of building
  # the site: a missing file means the merge step has not been run, so name it
  # instead of raising a raw Errno backtrace.
  def read_ledger(data_path)
    return JSON.parse(File.read(data_path)) if File.exist?(data_path)

    warn "no performance ledger data at #{data_path}."
    warn 'Generate it from a real benchmark run before rendering the page:'
    warn '  bundle exec rake perf:corpus'
    warn '  bundle exec rake perf:ruby        # Ruby native + pure-Ruby lanes'
    warn '  bundle exec rake perf:comparators # Asciidoctor, commonmarker, Pandoc'
    warn '  bundle exec rake perf:merge       # writes docs/_data/performance/current.json'
    exit 1
  end

  def write_or_check(rendered, data_path:, out_path:, check:)
    if check
      existing = File.exist?(out_path) ? File.read(out_path) : nil
      if existing == rendered
        puts "performance page matches #{data_path}"
      else
        warn "performance page is stale against #{data_path}: " \
             "run `ruby scripts/render_performance.rb --data #{data_path} --out #{out_path}`"
        exit 1
      end
    else
      File.write(out_path, rendered)
      puts "wrote #{out_path} from #{data_path}"
    end
  end

  def parse_args(argv)
    opts = {}
    i = 0
    while i < argv.size
      case argv[i]
      when '--data' then opts[:data] = argv[i + 1]
                         i += 1
      when '--out' then opts[:out] = argv[i + 1]
                        i += 1
      when '--check' then opts[:check] = true
      else raise ArgumentError, "unknown argument: #{argv[i]}"
      end
      i += 1
    end
    opts
  end

  def render(ledger)
    @ledger = ledger
    @budget_index = budget_index(ledger)
    @result_index = nil
    out = +''
    front_matter(out)
    purpose(out)
    environment(out)
    corpora(out)
    how_measured(out)
    reproduction(out)
    ledger_runtimes.each do |format|
      format_section(out, format)
    end
    ruby_vs_rust(out)
    comparators(out)
    budgets_section(out)
    findings_section(out)
    lane_notes(out)
    out
  end

  # ---- sections -----------------------------------------------------------

  def front_matter(out)
    out << <<~ADOC
      ---
      title: Performance Ledger
      parent: References
      nav_order: 44
      ---

      = Performance Ledger

    ADOC
  end

  def purpose(out)
    out << <<~ADOC
      == Purpose

      This page is the public performance ledger: measured throughput of the Ceradoc
      runtimes across three corpora, compared with Asciidoctor, commonmarker and
      Pandoc where each tool exists for the pair, with the regression budgets the
      pull-request performance job enforces.

      Nothing here is hand-edited. The data is `docs/_data/performance/current.json`,
      a dated copy is kept under `docs/_data/performance/history/`, and this page is
      generated from it by `scripts/render_performance.rb`. Each run of
      `.github/workflows/performance.yml` writes the merged ledger as a CI artifact
      and `docs.yml` fails when this page drifts from the data.

    ADOC
  end

  def environment(out)
    env = @ledger['environment'] || {}
    out << "== Environment\n\n"
    out << "[cols=\"1,3\"]\n|===\n|Field |Value\n\n"
    row(out, 'Measured', @ledger['generated_at'])
    row(out, 'Runner', env['runner'])
    row(out, 'OS', env['os'])
    row(out, 'CPU', env['cpu'])
    row(out, 'Ruby', env['ruby'])
    row(out, 'Rust', env['rust'])
    row(out, 'Node', env['node'])
    row(out, 'Python', env['python'])
    row(out, 'ceradoc gem', env['gem_version'])
    row(out, 'Engine (`ceradoc-rs` rev)', env['engine_rev'])
    (env['comparators'] || {}).sort.each do |tool, version|
      row(out, "Comparator: #{tool}", version)
    end
    cal = @ledger['calibration']
    row(out, 'Calibration', "#{cal['seconds']} s for `#{cal['workload']}`") if cal
    row(out, 'Corpus commit', @ledger['corpus_commit'])
    out << "|===\n\n"
    out << 'The calibration workload is a fixed CPU-bound loop (SHA-256 of a fixed ' \
           '1 MiB buffer, 20 rounds, best of 3) measured on the same runner as the ' \
           'benchmarks; the budget gate scales the committed baseline by the ratio ' \
           "of calibration times so a slower runner does not read as a regression.\n\n"
  end

  def corpora(out)
    out << "== Corpora\n\n"
    out << "[%header,cols=\"1,1,1,1,2\"]\n|===\n" \
           "|Format |Corpus |Documents |Bytes |SHA-256\n\n"
    FORMATS.each do |format|
      CORPORA.each do |corpus|
        entry = @ledger.dig('corpus', 'formats', format, corpus)
        next unless entry

        out << "|#{format} |#{corpus} |#{entry['documents']} |#{entry['bytes']} " \
               "|`#{entry['sha256']}`\n"
      end
    end
    out << "|===\n\n"
    out << 'Every runtime measures these exact bytes (the merge step checks each ' \
           "fragment's manifest hash and records a finding when one differs). " \
           "Reproduce the corpus with `#{REPRO_CORPUS}`.\n\n"
  end

  def how_measured(out)
    out << <<~ADOC
      == How the numbers are measured

      * Throughput is total corpus bytes divided by the median wall-clock time of one
        full pass over the corpus; MB/s means 1,000,000 bytes per second.
      * A pass is repeated until at least 0.5 s has elapsed (at most 5 passes) after
        an untimed warm-up pass; the reported time is the median pass.
      * `parse` is text to the binding's format model (Ruby model object, JSON text
        for Python/TypeScript, serde value for Rust); `parse → CoreModel` is text to
        CoreModel; `serialize` is CoreModel to the source format's text;
        `convert` is bytes-in/bytes-out to the other text format; `convert → HTML`
        is text to HTML where the runtime exposes it.
      * Each runtime uses its own public binding surface. The TypeScript/WASM
        AsciiDoc calls receive the sealed artifact string (308 KB) per call, which
        is part of the measured cost; the Python and WASM bindings expose no HTML
        conversion, so that row is absent for them.
      * The pure-Ruby lane is `CERADOC_NATIVE=0`; its parse stages still run through
        the native engine because the Ruby parsers were removed in #543.

    ADOC
  end

  def reproduction(out)
    out << <<~ADOC
      == Reproduction

      [source,bash]
      ----
      bundle install
      cd ceradoc && bundle exec rake compile:dev && cd ..
      #{REPRO_CORPUS}
      #{REPRO_RUBY}
      #{REPRO_RUST}
      #{REPRO_PYTHON}
      #{REPRO_NODE}
      #{REPRO_COMPARATORS}
      bundle exec ruby bench/perf/merge.rb --fragments tmp/perf-results \\
        --corpus tmp/perf-corpus --baseline docs/_data/performance/current.json \\
        --budgets docs/_data/performance/budgets.json \\
        --out docs/_data/performance/current.json
      bundle exec ruby scripts/render_performance.rb \\
        --data docs/_data/performance/current.json \\
        --out docs/_references/performance.adoc
      ----

      The Rust, Python and TypeScript lanes need the sibling checkouts: ceradoc-rs
      at the engine revision pinned by `bench/perf/rust/Cargo.toml`, a ceradoc-py
      wheel built with maturin, and a ceradoc-ts wasm-pack build under Node.

    ADOC
  end

  def ledger_runtimes
    FORMATS
  end

  def format_section(out, format)
    out << "== #{format.capitalize}\n\n"
    CORPORA.each do |corpus|
      corpus_table(out, format, corpus)
    end
  end

  def corpus_table(out, format, corpus)
    info = @ledger.dig('corpus', 'formats', format, corpus)
    return unless info

    out << "=== #{corpus} — #{info['documents']} documents, #{info['bytes']} bytes\n\n"
    out << "[%header,cols=\"2,2,1,1,1,3\"]\n|===\n" \
           "|Runtime |Stage |MB/s |Budget |Verdict |Notes\n\n"
    ledger_runtimes.each do |runtime|
      data = @ledger.dig('runtimes', runtime)
      next unless data

      STAGE_ORDER.each do |stage|
        entry = find_result(runtime, format, corpus, stage)
        next unless entry

        budget = @budget_index[[runtime, format, corpus, stage]]
        out << "|#{cell(RUNTIME_LABELS.fetch(runtime, runtime))} " \
               "|#{cell(stage_label(format, stage))} " \
               "|#{format_mbps(entry['throughput_bps'])} " \
               "|#{cell(budget_cell(budget))} " \
               "|#{cell(verdict_cell(budget))} " \
               "|#{cell(notes_cell(entry, data))}\n"
      end
    end
    out << "|===\n\n"
    out << "[small]#Reproduce: `#{REPRO_CORPUS}` then `#{REPRO_RUBY}` (Ruby lanes), " \
           "`#{REPRO_RUST}` (Rust), `#{REPRO_PYTHON}` (Python), `#{REPRO_NODE}` " \
           "(TypeScript/WASM). CI: `.github/workflows/performance.yml`.#\n\n"
  end

  def notes_cell(entry, data)
    parts = []
    parts << "#{entry['documents']} docs" if entry['documents']
    parts << "n/a: #{data['unavailable_stages'].join(', ')}" if data['unavailable_stages']&.include?(entry['stage'])
    parts.join('; ')
  end

  def ruby_vs_rust(out)
    out << "== Ruby native lane vs Rust core\n\n"
    out << 'Same engine revision, same corpus bytes. The ratio is Ruby native ' \
           'throughput divided by Rust throughput; a ratio of 2x or more (or 0.5x ' \
           "or less) is flagged as a finding below rather than left as a footnote.\n\n"
    out << "[%header,cols=\"1,1,2,1,1,1\"]\n|===\n" \
           "|Format |Corpus |Stage |Ruby native MB/s |Rust MB/s |Ratio\n\n"
    FORMATS.each do |format|
      CORPORA.each do |corpus|
        %w[parse parse_to_core serialize convert].each do |stage|
          ruby = find_result('ruby-native', format, corpus, stage)
          rust = find_result('rust', format, corpus, stage)
          next unless ruby && rust

          ratio = ruby['throughput_bps'].to_f / rust['throughput_bps']
          out << "|#{format} |#{corpus} |#{cell(stage_label(format, stage))} " \
                 "|#{format_mbps(ruby['throughput_bps'])} " \
                 "|#{format_mbps(rust['throughput_bps'])} |#{format('%.2f', ratio)}x\n"
        end
      end
    end
    out << "|===\n\n"
    out << "[small]#Reproduce: `#{REPRO_RUBY}` and `#{REPRO_RUST}`.#\n\n"
  end

  def comparators(out)
    out << "== Comparison with other converters\n\n"
    out << 'All tools convert the same corpus bytes to HTML: Asciidoctor and ' \
           'commonmarker per document, Pandoc in one invocation per corpus over the ' \
           'concatenated documents, and the Ceradoc runtimes through their ' \
           "`convert → HTML` lane.\n\n"
    FORMATS.each do |format|
      out << "=== #{format.capitalize} → HTML\n\n"
      out << "[%header,cols=\"2,1,1,1,1\"]\n|===\n" \
             "|Tool |Version |fixtures |vectors |synthetic-1mb\n\n"
      rows = comparator_rows(format)
      rows.each do |row_data|
        out << "|#{cell(row_data[:label])} |#{cell(row_data[:version])} " \
               "|#{row_data[:cells].map { |c| cell(c) }.join(' | ')}\n"
      end
      out << "|===\n\n"
      out << "[small]#Reproduce: `#{REPRO_COMPARATORS}` (Asciidoctor, commonmarker, " \
             "Pandoc), `#{REPRO_RUBY}` and `#{REPRO_RUST}` (Ceradoc). " \
             "Versions are pinned in `.github/workflows/performance.yml`.#\n\n"
    end
    unavailable = @ledger['comparator_unavailable'] || []
    return if unavailable.empty?

    out << 'Not measured in this run: ' \
           "#{unavailable.map { |u| "`#{u['tool']}` (#{u['reason']})" }.join(', ')}.\n\n"
  end

  def comparator_rows(format)
    rows = []
    %w[ruby-native rust].each do |runtime|
      next unless @ledger.dig('runtimes', runtime)

      cells = CORPORA.map do |corpus|
        entry = find_result(runtime, format, corpus, 'convert_html')
        entry ? format_mbps(entry['throughput_bps']) : '—'
      end
      next if cells.all?('—')

      rows << { label: "Ceradoc #{RUNTIME_LABELS.fetch(runtime, runtime)}",
                version: ceradoc_version(runtime),
                cells: }
    end
    comparators_for(format).group_by { |e| [e['tool'], e['version']] }.each do |(tool, version), entries|
      by_corpus = entries.to_h { |e| [e['corpus'], e] }
      cells = CORPORA.map do |corpus|
        entry = by_corpus[corpus]
        entry ? format_mbps(entry['throughput_bps']) : '—'
      end
      label = tool
      reader = entries.first['reader']
      label += " (`--from #{reader}`)" if reader
      rows << { label:, version:, cells: }
    end
    rows
  end

  def comparators_for(format)
    Array(@ledger['comparators']).select { |e| e['input_format'] == format }
  end

  def ceradoc_version(runtime)
    return @ledger.dig('environment', 'gem_version') if runtime == 'ruby-native'

    rev = @ledger.dig('environment', 'engine_rev')
    rev ? "engine #{rev[0, 12]}" : @ledger.dig('runtimes', runtime, 'version')
  end

  def budgets_section(out)
    budgets = @ledger['budgets'] || {}
    tolerance = budgets['tolerance_pct']
    entries = budgets['entries'] || []
    out << "== Regression budgets\n\n"
    out << if tolerance
             'The pull-request performance job fails when a gated convert throughput ' \
               "falls more than *#{tolerance}%* below the committed baseline " \
               '(`docs/_data/performance/current.json`), after scaling the baseline by ' \
               "the calibration ratio (`#{budgets['workload']}`). A failing gate names " \
               "the runtime, format, corpus and the delta.\n\n"
           else
             "No budget thresholds are configured yet.\n\n"
           end
    out << 'The reproduction command is `bundle exec ruby bench/perf/budget.rb ' \
           '--baseline docs/_data/performance/current.json --current ' \
           "tmp/performance/current.json --budgets docs/_data/performance/budgets.json`.\n\n"
    return if entries.empty?

    out << "[%header,cols=\"2,1,1,2,1,1,1,1\"]\n|===\n" \
           "|Runtime |Format |Corpus |Stage |Baseline MB/s |Current MB/s |Δ |Status\n\n"
    entries.each do |entry|
      delta = entry['delta_pct']
      delta_text = if delta.nil?
                     '—'
                   else
                     "#{delta.positive? ? '+' : ''}#{delta}%"
                   end
      out << "|#{entry['runtime']} |#{entry['format']} |#{entry['corpus']} " \
             "|#{cell(stage_label(entry['format'], entry['stage']))} " \
             "|#{format_mbps(entry['calibrated_baseline_bps'])} " \
             "|#{format_mbps(entry['current_bps'])} |#{delta_text} |#{entry['status']}\n"
    end
    out << "|===\n\n"
    out << '`seed` means the ledger had no committed baseline to compare the measurement ' \
           'against (the first ledger); `ok` is within budget; `REGRESSED` is beyond it; ' \
           "`missing` means the current run has no measurement for that entry.\n\n"
  end

  def findings_section(out)
    findings = Array(@ledger['findings'])
    out << "== Findings\n\n"
    if findings.empty?
      out << 'No finding was flagged in this run: every runtime produced identical ' \
             'text outputs for the text-output stages, and the Ruby native lane stayed ' \
             "within 2x of the Rust core on every engine stage.\n\n"
      return
    end
    findings.each do |finding|
      out << "* *#{finding['kind']}* — #{cell(finding['message'])}\n"
    end
    out << "\n"
  end

  def lane_notes(out)
    out << "== Lane notes\n\n"
    ledger_runtimes.each do |runtime|
      data = @ledger.dig('runtimes', runtime)
      next unless data

      notes = Array(data['notes'])
      out << "=== #{RUNTIME_LABELS.fetch(runtime, runtime)} #{data['version']}\n\n"
      out << "* Binding: #{data['binding']}\n"
      out << "* Engine revision: `#{data.dig('engine', 'rev')}`\n"
      notes.each { |note| out << "* #{cell(note)}\n" }
      out << "\n"
    end
  end

  # ---- helpers ------------------------------------------------------------

  def budget_index(ledger)
    entries = Array(ledger.dig('budgets', 'entries'))
    entries.to_h do |entry|
      [entry.values_at('runtime', 'format', 'corpus', 'stage'), entry]
    end
  end

  def find_result(runtime, format, corpus, stage)
    @result_index ||= {}
    key = [runtime, format, corpus, stage]
    return @result_index[key] if @result_index.key?(key)

    entry = Array(@ledger.dig('runtimes', runtime, 'results')).find do |candidate|
      candidate['format'] == format && candidate['corpus'] == corpus && candidate['stage'] == stage
    end
    @result_index[key] = entry
  end

  def budget_cell(budget)
    return '—' unless budget

    "-#{budget['allowed_pct']}%"
  end

  def verdict_cell(budget)
    return '—' unless budget

    case budget['status']
    when 'seed' then 'seed'
    when 'missing' then 'missing'
    else
      delta = budget['delta_pct']
      delta_text = if delta.nil?
                     ''
                   else
                     " (#{delta.positive? ? '+' : ''}#{delta}%)"
                   end
      "#{budget['status']}#{delta_text}"
    end
  end

  def stage_label(format, stage)
    return CONVERT_LABELS[format] if stage == 'convert'

    STAGE_LABELS.fetch(stage, stage)
  end

  def format_mbps(bps)
    return '—' if bps.nil?

    Kernel.format('%.2f', bps.to_f / 1_000_000.0)
  end

  def row(out, key, value)
    out << "|#{cell(key)} |#{cell(value)}\n"
  end

  def cell(value)
    return '—' if value.nil?

    value.to_s.gsub('|', '\\|').gsub(/\s*\n\s*/, ' ')
  end
end

RenderPerformance.main(ARGV) if $PROGRAM_NAME == __FILE__
