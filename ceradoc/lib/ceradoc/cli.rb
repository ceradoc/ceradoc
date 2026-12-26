# frozen_string_literal: true

require 'thor'
require 'yaml'
require 'fileutils'

module Ceradoc
  class CLI < Thor
    package_name 'Ceradoc'

    # Diagnostic severities, most severe first — the order --fail_on reads.
    SEVERITY_ORDER = %w[error warning info hint].freeze

    def self.exit_on_failure?
      true
    end

    desc 'convert FILE', 'Convert a document (or a --batch of documents) from one format to another'
    option :to, aliases: '-t', desc: 'Target format (adoc, html, md)', type: :string
    option :output, aliases: '-o', desc: 'Output file path (default: stdout)', type: :string
    option :from, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    option :batch, desc: 'Convert many documents in parallel (#674): a file glob or a YAML manifest',
                   type: :string
    option :workers, desc: 'Worker Ractors for --batch (default: the processor count)', type: :numeric
    option :output_dir, desc: 'Directory --batch writes each output to (default: outputs are not written)',
                        type: :string
    option :theme, desc: 'HTML theme (classic, modern)', type: :string, default: 'classic'
    option :verbose, desc: 'Enable verbose output', type: :boolean, default: false
    option :asset_delivery, desc: 'Asset delivery mode (embedded, external)', type: :string, default: 'embedded'
    option :toc, desc: 'Include table of contents', type: :boolean, default: false
    option :toc_levels, desc: 'TOC depth (1-5)', type: :numeric, default: 2
    option :section_numbers, desc: 'Enable section numbering', type: :boolean, default: false
    option :section_number_levels, desc: 'Section numbering depth (1-6)', type: :numeric, default: 3
    option :lang, desc: 'Document language code', type: :string, default: 'en'
    option :resolve_includes, desc: 'Resolve include:: directives inline (default: leave as link nodes)',
                              type: :boolean, default: false
    option :base_dir, desc: 'Base directory for include resolution (default: dirname of FILE)',
                      type: :string
    option :missing_include, desc: 'Policy for missing includes: error, warn, silent, passthrough',
                             type: :string, default: 'error'
    option :max_include_depth, desc: 'Maximum include nesting depth', type: :numeric,
                               default: 64
    option :allow_unsafe_includes, desc: 'Disable path-traversal protection (asciidoctor :unsafe mode)',
                                   type: :boolean, default: false
    option :allow_unresolved_includes, desc: 'Allow serialization with unresolved includes ' \
                                             '(formats that cannot represent them drop them)',
                                       type: :boolean, default: false
    def convert(file = nil)
      return batch_convert(options[:batch]) if options[:batch]

      unless file
        error 'Error: FILE is required unless --batch is given.'
        exit 1
      end

      source_format = resolve_format(file, :from)
      target_format = options[:to] ? Ceradoc.normalize_format(options[:to]) : Ceradoc.resolve_output_format(options[:output])

      unless source_format && target_format
        error 'Error: Could not determine format. Use --from and --to options.'
        exit 1
      end

      unless Ceradoc.serialize_format?(target_format)
        error "Error: Converting to #{target_format} is not yet supported."
        exit 1
      end

      verbose_log "Converting #{file} (#{source_format}) to #{target_format}"

      if (fast = native_convert_result(file, source_format, target_format))
        write_output(fast, options[:output])
        return
      end

      doc = Ceradoc.parse_file(file, format: source_format)
      doc = resolve_includes!(doc, file) if options[:resolve_includes]

      opts = build_convert_options
      result = Ceradoc.serialize(doc, to: target_format, **opts)
      write_output(result, options[:output])
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue StandardError => e
      error "Error: #{e.message}"
      verbose_log e.backtrace.join("\n") if options[:verbose]
      exit 1
    end

    desc 'formats', 'List supported formats'
    def formats
      caps = Ceradoc.format_capabilities

      puts 'Supported formats:'
      puts ''
      puts '  Source formats (can read):'
      caps.each { |name, c| puts "    - #{name}" if c[:parse] }
      puts ''
      puts '  Target formats (can write):'
      caps.each { |name, c| puts "    - #{name}" if c[:serialize] }
    end

    desc 'version', 'Display Ceradoc version'
    def version
      puts "Ceradoc #{Ceradoc::VERSION}"
    end

    desc 'select FILE', 'Output the document content in the selected language (#127)'
    option :lang, aliases: '-l', required: true,
                  desc: 'Language code to select (canonical, e.g. ja; legacy jp accepted)', type: :string
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    option :to, desc: 'Output format (default: the source format)', type: :string
    option :output, aliases: '-o', desc: 'Output file path (default: stdout)', type: :string
    option :verbose, desc: 'Enable verbose output', type: :boolean, default: false
    def select(file)
      source_format = resolve_format(file)
      unless source_format
        error 'Error: Could not determine format. Use --format option.'
        exit 1
      end

      target_format = options[:to] ? Ceradoc.normalize_format(options[:to]) : source_format
      unless Ceradoc.serialize_format?(target_format)
        error "Error: Serializing to #{target_format} is not yet supported."
        exit 1
      end

      verbose_log "Selecting language #{options[:lang]} from #{file} (#{source_format})"

      doc = Ceradoc.parse_file(file, format: source_format)
      tree = CoreModel::LanguageSelector.select(doc, options[:lang])
      write_output(Ceradoc.serialize(tree, to: target_format), options[:output])
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue ArgumentError => e
      error "Error: #{e.message}"
      exit 1
    end

    desc 'format FILE', 'Canonical-format a document (like rufo, #110)'
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    option :in_place, aliases: '-i', desc: 'Rewrite the file in place', type: :boolean, default: false
    option :check, desc: 'Exit 1 when the file is not canonically formatted (no rewrite)', type: :boolean, default: false
    def format(file)
      source_format = resolve_format(file)
      unless source_format
        error 'Error: Could not determine format. Use --format option.'
        exit 1
      end

      formatted = Ceradoc.context.get_format(source_format).format(File.read(file))
      if formatted.nil?
        error "Error: No formatter available for #{source_format}"
        exit 1
      end

      if options[:check]
        if formatted == File.read(file)
          puts '✓ Already formatted'
        else
          error "✗ #{file} is not canonically formatted"
          exit 1
        end
      elsif options[:in_place]
        File.write(file, formatted) unless formatted == File.read(file)
        puts "Formatted #{file}"
      else
        puts formatted
      end
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    end

    desc 'fmt [FILES...]', 'Canonical-format files of any format (#671)'
    long_desc <<~LONGDESC
      Canonical-format files with the per-format formatter (#110, #671): the
      format model serialized canonically plus the stable layout policy.

      With no FILES, or with -, the text is read from stdin and the canonical
      text written to stdout (--format is then required, there being no
      extension to detect). --check never rewrites: it names every file that
      is not canonical and exits 1, which is what CI wants. --write rewrites
      in place; with neither, each file's canonical text goes to stdout.
    LONGDESC
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension; required for stdin)',
                    type: :string
    option :check, desc: 'Exit 1 when a file is not canonically formatted (no rewrite)',
                   type: :boolean, default: false
    option :write, aliases: '-w', desc: 'Rewrite the files in place', type: :boolean, default: false
    def fmt(*files)
      return fmt_stream if files.empty? || files == ['-']

      if options[:check] && options[:write]
        error 'Error: --check and --write are mutually exclusive'
        exit 1
      end

      unformatted = files.reject { |file| fmt_file(file) }
      return unless options[:check]
      return if unformatted.empty?

      error "✗ #{unformatted.length} of #{files.length} file(s) not canonically formatted"
      exit 1
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue ArgumentError => e
      error "Error: #{e.message}"
      exit 1
    end

    desc 'lint FILE...', 'Lint documents with model-driven rules (ADOC001...)'
    option :format, desc: 'Output channel: text, json, sarif, lsp',
                    type: :string, default: 'text'
    option :source_format, aliases: '-f', desc: 'Source format (auto-detected from extension)',
                           type: :string
    option :only, desc: 'Run only these rule ids', type: :array
    option :except, desc: 'Skip these rule ids', type: :array
    option :fail_on, desc: 'Lowest severity that fails the run: error, warning, any',
                     type: :string, default: 'any'
    option :policy_layers, desc: 'Policy layer YAML files, later files win', type: :array
    def lint(*files)
      files.each do |file|
        unless File.exist?(file)
          error "Error: #{file} not found"
          exit 1
        end
      end

      source_format = resolve_format(files.first, :source_format) unless files.empty?
      diagnostics = Ceradoc::Lint.run(files, format: source_format,
                                             only: options[:only],
                                             except: options[:except])

      policy_layers = load_policy_layers
      findings = Ceradoc::Lint::Channel.prepare(diagnostics, policy_layers: policy_layers)
      output = Ceradoc::Lint::Channel.for(options[:format])
                                     .new(policy_layers: policy_layers)
                                     .emit(diagnostics)

      # Machines parse stdout: the document alone; summaries ride on
      # stderr so the exit code stays the machine signal.
      if options[:format] == 'text'
        puts output unless output.empty?
        report_summary(failing_findings(findings), below_threshold: below_threshold(findings))
      else
        puts output
        report_summary(failing_findings(findings), stderr: true,
                                                   below_threshold: below_threshold(findings))
      end
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue StandardError => e
      error "Error: #{e.message}"
      exit 1
    end

    desc 'validate FILE', 'Validate a document against its schema'
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    option :strict, desc: 'Enable strict validation mode', type: :boolean, default: false
    def validate(file)
      source_format = resolve_format(file)
      unless source_format
        error 'Error: Could not determine format. Use --format option.'
        exit 1
      end

      verbose_log "Validating #{file} (#{source_format})"

      result = Ceradoc.validate_file(file, format: source_format)

      if result.valid?
        puts '✓ Document is valid'
      else
        error "✗ #{result}"
        exit 1
      end
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue StandardError => e
      error "Error: #{e.message}"
      verbose_log e.backtrace.join("\n") if options[:verbose]
      exit 1
    end

    desc 'query FILE SELECTOR', 'Query document elements using CSS-like selectors'
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    option :output, aliases: '-o', desc: 'Output format (text, json)', type: :string, default: 'text'
    def query(file, selector)
      source_format = resolve_format(file)
      unless source_format
        error 'Error: Could not determine format. Use --format option.'
        exit 1
      end

      verbose_log "Querying #{file} with selector: #{selector}"

      doc = Ceradoc.parse_file(file, format: source_format)
      results = Ceradoc::Query.query(doc, selector)

      if results.empty?
        puts "No elements found matching: #{selector}"
      else
        case options[:output]
        when 'json'
          require 'json'
          puts JSON.pretty_generate(results.map { |r| Ceradoc.describe_element(r) })
        else
          puts "Found #{results.length} element(s):"
          results.each_with_index do |elem, i|
            puts "  #{i + 1}. #{Ceradoc.describe_element(elem)}"
          end
        end
      end
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue StandardError => e
      error "Error: #{e.message}"
      verbose_log e.backtrace.join("\n") if options[:verbose]
      exit 1
    end

    desc 'info FILE', 'Display document metadata and statistics'
    option :format, aliases: '-f', desc: 'Source format (auto-detected from extension)', type: :string
    def info(file)
      source_format = resolve_format(file)
      unless source_format
        error 'Error: Could not determine format. Use --format option.'
        exit 1
      end

      verbose_log "Analyzing #{file} (#{source_format})"

      doc = Ceradoc.parse_file(file, format: source_format)
      stats = Ceradoc.document_stats(doc)
      fi = Ceradoc.file_info(file)

      puts 'Document Information'
      puts '=' * 40
      puts "Format: #{source_format}"
      puts "File size: #{fi[:size]} bytes"
      puts "Line count: #{fi[:lines]}" if fi[:lines]
      puts "Title: #{stats[:title]}" if stats[:title]
      puts "Child elements: #{stats[:child_count]}" if stats[:child_count]

      if stats[:element_counts]&.any?
        puts ''
        puts 'Element Counts:'
        stats[:element_counts].each { |type, count| puts "  #{type}: #{count}" }
      end
    rescue Ceradoc::Error => e
      error "Error: #{e.message}"
      exit 1
    rescue StandardError => e
      error "Error: #{e.message}"
      verbose_log e.backtrace.join("\n") if options[:verbose]
      exit 1
    end

    map '-v' => :version, '--version' => :version

    private

    def resolve_format(file, option_key = :format)
      raw = options[option_key]
      raw ? Ceradoc.normalize_format(raw) : Ceradoc.detect_format(file)
    end

    # ---- fmt (#671) ----

    # stdin -> stdout, the shell-filter spelling of `fmt`.
    def fmt_stream
      source_format = options[:format] && Ceradoc.normalize_format(options[:format])
      unless source_format
        error 'Error: --format is required when formatting stdin'
        exit 1
      end

      print Ceradoc::Formatter.format($stdin.read, format: source_format)
    end

    # Canonicalize one file under the requested mode. Returns whether the
    # file already was canonical.
    def fmt_file(file)
      unless File.exist?(file)
        error "Error: #{file} not found"
        exit 1
      end

      current = File.read(file)
      formatted = fmt_text(current, file)
      return true if formatted == current

      if options[:check]
        error "✗ #{file} is not canonically formatted"
      elsif options[:write]
        File.write(file, formatted)
        puts "Formatted #{file}"
      else
        puts formatted
      end
      false
    end

    def fmt_text(text, file)
      source_format = resolve_format(file)
      unless source_format
        error "Error: Could not determine the format of #{file}. Use --format option."
        exit 1
      end

      Ceradoc::Formatter.format(text, format: source_format)
    end

    # Policy layers in precedence order (later files win), each a
    # PolicyLayer loaded with the generated YAML machinery.
    def load_policy_layers
      Array(options[:policy_layers]).map do |path|
        unless File.exist?(path)
          error "Error: policy layer #{path} not found"
          exit 1
        end

        Ceradoc::Lint::PolicyLayer.from_yaml(File.read(path))
      end
    end

    def report_summary(findings, stderr: false, below_threshold: 0)
      if findings.empty?
        message = below_threshold.zero? ? '✓ No lint findings' : "✓ No lint findings at this severity (#{below_threshold} below it)"
        stderr ? warn(message) : puts(message)
      else
        message = "✗ #{findings.size} finding(s)"
        stderr ? warn(message) : error(message)
        exit 1
      end
    end

    # ---- lint severity gate (#671) ----
    #
    # `--fail_on` names the lowest severity that fails the run, so CI can
    # gate on errors while a corpus still carries warnings. The default is
    # `any`, which is the behaviour the command always had.

    # The findings at or above the --fail_on threshold: the ones the exit
    # code answers to.
    def failing_findings(findings)
      index = threshold_index
      return findings if index.nil?

      findings.select { |finding| at_or_above?(finding, index) }
    end

    # The findings below the threshold — still reported, never fatal.
    def below_threshold(findings)
      index = threshold_index
      return 0 if index.nil?

      findings.count { |finding| !at_or_above?(finding, index) }
    end

    # The severity index of --fail_on, or nil when everything fails.
    def threshold_index
      threshold = options[:fail_on].to_s
      return nil if threshold.empty? || threshold == 'any'

      index = SEVERITY_ORDER.index(threshold)
      unless index
        error "Error: unknown --fail_on #{threshold.inspect} " \
              "(#{SEVERITY_ORDER.join(', ')}, any)"
        exit 1
      end
      index
    end

    def at_or_above?(finding, index)
      rank = SEVERITY_ORDER.index(finding.severity.to_s)
      rank && rank <= index
    end

    def write_output(content, output_file)
      if output_file
        File.write(output_file, content)
        verbose_log "Written to: #{output_file}"
      else
        puts content
      end
    end

    def verbose_log(message)
      warn "[verbose] #{message}" if options[:verbose]
    end

    def error(message)
      warn message
    end

    CONVERT_OPTIONS = %i[
      toc toc_levels section_numbers section_number_levels
      lang theme asset_delivery allow_unresolved_includes
    ].freeze
    private_constant :CONVERT_OPTIONS

    SYMBOL_OPTIONS = %i[theme asset_delivery].freeze
    private_constant :SYMBOL_OPTIONS

    def build_convert_options
      CONVERT_OPTIONS.each_with_object({}) do |key, opts|
        value = options[key]
        next unless value

        opts[key] = SYMBOL_OPTIONS.include?(key) ? value.to_sym : value
      end
    end

    # Bytes-in -> bytes-out fast path for the supported Rust converter
    # pairs (#544): plain AsciiDoc inputs without include/image/resolve
    # options convert through the shared engine without Ruby model
    # objects. Nil falls back to the normal parse + serialize pipeline.
    def native_convert_result(file, source_format, target_format)
      return nil if options[:resolve_includes]
      return nil unless source_format == :asciidoc
      return nil unless %i[markdown asciidoc].include?(target_format)
      return nil unless File.exist?(file)
      return nil unless Ceradoc::Hooks.list.none?

      text = File.read(file)
      return nil if text.match?(/^(?:include|embed)::/m)

      Ceradoc::Native.convert(text, from: source_format, to: target_format)
    end

    def resolve_includes!(doc, source_file)
      base_dir = options[:base_dir] || File.expand_path(File.dirname(source_file))
      verbose_log "Resolving includes against #{base_dir}"
      Ceradoc.resolve_includes(
        doc,
        base_dir: base_dir,
        missing_include: options[:missing_include].to_sym,
        max_depth: options[:max_include_depth],
        allow_unsafe: options[:allow_unsafe_includes],
        source_path: File.expand_path(source_file)
      )
    end

    # --batch (#674): convert a glob or a YAML manifest through
    # Ceradoc::Batch, write the outputs, and summarize. A failing input
    # is data in the summary; the exit code reflects it.
    def batch_convert(source)
      inputs, outputs, manifest = load_batch(source)
      from = Ceradoc.normalize_format(options[:from] || manifest[:from]) if options[:from] || manifest[:from]
      to = Ceradoc.normalize_format(options[:to] || manifest[:to]) if options[:to] || manifest[:to]
      unless to
        error 'Error: --to is required with --batch.'
        exit 1
      end
      if inputs.empty?
        error "Error: --batch matched no documents: #{source}"
        exit 1
      end

      batch = Ceradoc::Batch.new(workers: options[:workers])
      verbose_log "Converting #{inputs.size} documents (#{from || 'auto'} -> #{to}) with up to #{batch.workers} workers"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      results = batch.convert_all(inputs, from: from, to: to)
      write_batch_outputs(results, outputs, to) if options[:output_dir]
      report_batch(results, batch, to, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)

      exit 1 if results.any? { |result| !result.ok? }
    end

    # The inputs of a --batch source: a YAML manifest (from/to/inputs,
    # each entry a path or a map of path, format, options and output) or
    # a file glob. Returns the inputs, their explicit output names (nil
    # for a glob) and the manifest's from/to.
    def load_batch(source)
      return [Dir.glob(source).map { |path| Ceradoc::Batch::Input.new(path: path) }, nil, {}] unless
        File.file?(source) && source.match?(/\.ya?ml\z/i)

      manifest = YAML.safe_load_file(source) || {}
      entries = Array(manifest['inputs']).map { |entry| entry.is_a?(Hash) ? entry : { 'path' => entry } }
      outputs = entries.map { |entry| entry.delete('output') }
      [entries.map { |entry| Ceradoc::Batch::Input.coerce(entry) }, outputs,
       { from: manifest['from'], to: manifest['to'] }]
    end

    def write_batch_outputs(results, outputs, to)
      extension = Ceradoc.context.registry.options_for(to)&.fetch(:extensions)&.first || ".#{to}"
      FileUtils.mkdir_p(options[:output_dir])
      results.each_with_index do |result, index|
        next unless result.ok?
        next unless result.input.path || outputs&.dig(index)

        name = outputs&.dig(index) || "#{File.basename(result.input.path, '.*')}#{extension}"
        target = File.join(options[:output_dir], name)
        FileUtils.mkdir_p(File.dirname(target))
        File.write(target, result.output)
      end
      verbose_log "Outputs written to: #{options[:output_dir]}"
    end

    def report_batch(results, batch, to, elapsed)
      failed = results.reject(&:ok?)
      diagnostics = results.flat_map(&:diagnostics)
      puts "Converted #{results.size - failed.size} of #{results.size} documents to #{to} " \
           "in #{elapsed.round(2)}s (#{batch.execution}, #{batch.workers} workers)"
      puts 'Outputs not written: pass --output-dir DIR to write them.' unless options[:output_dir]
      Ceradoc::Lint::Diagnostic::SEVERITIES.each do |severity|
        count = diagnostics.count { |diagnostic| diagnostic.severity == severity }
        puts "  #{severity}: #{count}" if count.positive?
      end
      puts '  no diagnostics' if diagnostics.empty?
      failed.each { |result| error "  failed: #{result.input.anchor}: #{result.error}" }
    end
  end
end
