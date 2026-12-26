# frozen_string_literal: true

# Shared helpers for the performance-ledger harnesses (#673): corpus loading,
# the timing loop, the calibration workload, and fragment I/O. See
# docs/_references/performance.adoc and docs/_data/performance/current.json.
#
# Only the standard library is required.

require 'digest'
require 'json'
require 'rbconfig'

module Perf
  FORMATS = %w[asciidoc markdown].freeze
  CORPORA = %w[fixtures vectors synthetic-1mb].freeze
  STAGES = %w[parse parse_to_core serialize convert convert_html].freeze

  # A fixed CPU-bound workload measured on the same runner as the
  # benchmarks. A slower runner takes longer here, so the ledger can
  # calibrate the committed baseline to the current runner before calling a
  # drop in throughput a regression.
  CALIBRATION_WORKLOAD = 'sha256_1mb_x20'
  CALIBRATION_DATA = ('0123456789abcdef' * 65_536).freeze
  CALIBRATION_ROUNDS = 20

  # One timed pass must last at least MIN_PASS_SECONDS (or MAX_PASSES runs
  # are made); the reported duration is the median pass.
  MIN_PASS_SECONDS = 0.5
  MAX_PASSES = 5

  module_function

  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def parse_options(argv, defaults = {})
    opts = defaults.dup
    i = 0
    while i < argv.size
      case argv[i]
      when '--corpus' then opts[:corpus] = argv[i + 1]
                           i += 1
      when '--runtime' then opts[:runtime] = argv[i + 1]
                            i += 1
      when '--out' then opts[:out] = argv[i + 1]
                        i += 1
      when '--data' then opts[:data] = argv[i + 1]
                         i += 1
      when '--baseline' then opts[:baseline] = argv[i + 1]
                             i += 1
      when '--current' then opts[:current] = argv[i + 1]
                            i += 1
      when '--budgets' then opts[:budgets] = argv[i + 1]
                            i += 1
      when '--fragments' then opts[:fragments] = argv[i + 1]
                              i += 1
      when '--history-dir' then opts[:history_dir] = argv[i + 1]
                                i += 1
      when '--check' then opts[:check] = true
      when '--wasm' then opts[:wasm] = argv[i + 1]
                         i += 1
      when '--only' then opts[:only] = argv[i + 1].split(',')
                         i += 1
      when '--generated-at' then opts[:generated_at] = argv[i + 1]
                                 i += 1
      else raise ArgumentError, "unknown argument: #{argv[i]}"
      end
      i += 1
    end
    opts
  end

  def read_manifest(corpus_dir)
    JSON.parse(File.read(File.join(corpus_dir, 'manifest.json')))
  end

  # Documents of one (format, corpus) as [{name:, text:, bytes:}], name-sorted.
  def documents(corpus_dir, format, corpus)
    dir = File.join(corpus_dir, format, corpus)
    raise ArgumentError, "missing corpus directory: #{dir}" unless File.directory?(dir)

    Dir[File.join(dir, '*')].select { |path| File.file?(path) }.sort.map do |path|
      text = File.read(path, encoding: 'UTF-8')
      { name: File.basename(path), text: text, bytes: text.bytesize }
    end
  end

  def items(documents)
    documents.map { |doc| { name: doc[:name], payload: doc[:text], bytes: doc[:bytes] } }
  end

  def error_entry(name, error)
    { 'document' => name, 'error' => "#{error.class}: #{error.message.to_s[0, 200]}" }
  end

  # Runs the block once over every item (untimed) so failing documents are
  # excluded and can be listed; returns [accepted_items_with_output, errors].
  def accept(items)
    accepted = []
    errors = []
    items.each do |item|
      accepted << item.merge(output: yield(item[:payload]))
    rescue StandardError, SystemStackError => e
      errors << error_entry(item[:name], e)
    end
    [accepted, errors]
  end

  # Times one stage over the accepted items. The block's first invocation
  # pass doubles as the warm-up and, when `digest` is true, its text outputs
  # are hashed so the merge step can verify runtimes produced the same
  # bytes. Returns [result_hash, errors].
  def measure(items:, digest: false)
    outputs = []
    accepted = []
    errors = []
    items.each do |item|
      outputs << yield(item[:payload])
      accepted << item
    rescue StandardError, SystemStackError => e
      errors << error_entry(item[:name], e)
    end

    passes = []
    loop do
      started = clock
      accepted.each { |item| yield(item[:payload]) }
      passes << (clock - started)
      break if passes.sum >= MIN_PASS_SECONDS || passes.size >= MAX_PASSES
    end

    median = passes.sort[passes.size / 2]
    bytes = accepted.sum { |item| item[:bytes] }
    result = {
      'documents' => accepted.size,
      'bytes' => bytes,
      'iterations' => passes.size,
      'seconds_per_iteration' => median.round(6),
      'throughput_bps' => median.positive? ? (bytes / median).round(1) : 0.0
    }
    result['output_sha256'] = digest_outputs(outputs) if digest
    [result, errors]
  end

  def digest_outputs(outputs)
    inner = outputs.map { |output| Digest::SHA256.hexdigest(output.to_s) }
    Digest::SHA256.hexdigest(inner.join("\n"))
  end

  def calibrate
    times = Array.new(3) do
      started = clock
      CALIBRATION_ROUNDS.times { Digest::SHA256.digest(CALIBRATION_DATA) }
      clock - started
    end
    { 'workload' => CALIBRATION_WORKLOAD, 'seconds' => times.min.round(6) }
  end

  def engine_rev
    cargo = File.expand_path('../../ceradoc/ext/ceradoc_native/Cargo.toml', __dir__)
    File.read(cargo)[/rev\s*=\s*"([0-9a-f]{40})"/, 1]
  end

  def environment
    {
      'runner' => ENV.fetch('RUNNER_NAME', 'local'),
      'os' => os_name,
      'cpu' => cpu_model
    }
  end

  def os_name
    uname = `uname -sm 2>/dev/null`.strip
    uname.empty? ? RbConfig::CONFIG['host_os'] : uname
  end

  def cpu_model
    if File.exist?('/proc/cpuinfo')
      line = File.read('/proc/cpuinfo')[/^model name\s*:\s*(.+)$/, 1]
      return line.strip if line
    end
    brand = `sysctl -n machdep.cpu.brand_string 2>/dev/null`.strip
    brand unless brand.empty?
  rescue StandardError
    nil
  end

  def write_json(path, data)
    require 'fileutils'
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{JSON.pretty_generate(data)}\n")
  end

  def result(format, corpus, stage, measured, note: nil)
    entry = { 'format' => format, 'corpus' => corpus, 'stage' => stage }.merge(measured)
    entry['note'] = note if note
    entry
  end
end
