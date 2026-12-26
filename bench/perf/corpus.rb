# frozen_string_literal: true

# Materialise the public performance-ledger corpus (#673).
#
#   ruby bench/perf/corpus.rb --out tmp/perf-corpus
#
# Builds one directory every runtime harness reads, so each runtime measures
# the same bytes from the same checkout:
#
#   OUT/manifest.json                    counts, bytes and SHA-256 per corpus
#   OUT/<format>/fixtures/*              the roundtrip fixture corpus (corpus.yml)
#   OUT/<format>/vectors/*               the sealed vector corpus (hub layer inputs)
#   OUT/asciidoc/synthetic-1mb/*         generated ~1 MiB synthetic document
#   OUT/markdown/synthetic-1mb/*         generated ~1 MiB synthetic document
#
# Only the standard library is used: the corpus job runs without a bundle and
# the other runtime jobs call this script with the runner's system Ruby.

require 'digest'
require 'fileutils'
require 'json'
require 'yaml'

module PerfCorpus
  REPO_ROOT = File.expand_path('../..', __dir__)
  CORPUS_CONFIG = File.join(REPO_ROOT, 'roundtrip', 'corpus.yml')
  VECTORS_ROOT = File.join(REPO_ROOT, 'roundtrip', 'vectors')

  # Formats whose fixtures and vectors are materialised. `asciidoc` and
  # `markdown` are the native-lane formats the runtime matrix measures; `rst`
  # and `latex` exist for the Pandoc comparator (comparators.rb).
  FORMATS = %w[asciidoc markdown rst latex].freeze
  SYNTHETIC_FORMATS = %w[asciidoc markdown].freeze
  SYNTHETIC_TARGET_BYTES = 1_048_576

  module_function

  def main(argv)
    out = parse_args(argv)
    FileUtils.rm_rf(out)
    FileUtils.mkdir_p(out)

    formats = {}
    files = {}
    FORMATS.each do |format|
      files[format] = {}
      formats[format] = {}
      fixture = materialise_fixtures(format, out)
      vector = materialise_vectors(format, out)
      formats[format]['fixtures'] = fixture
      formats[format]['vectors'] = vector
      files[format]['fixtures'] = fixture.delete('names')
      files[format]['vectors'] = vector.delete('names')
    end

    SYNTHETIC_FORMATS.each do |format|
      entry = materialise_synthetic(format, out)
      formats[format]['synthetic-1mb'] = entry
      files[format]['synthetic-1mb'] = entry.delete('names')
    end

    manifest = {
      'schema' => 1,
      'generated_by' => 'bench/perf/corpus.rb',
      'commit' => git_commit,
      'formats' => formats
    }
    manifest['manifest_sha256'] = Digest::SHA256.hexdigest(canonical(formats))
    File.write(File.join(out, 'manifest.json'), "#{JSON.pretty_generate(manifest)}\n")
    files.each do |fmt, corpora|
      corpora.each_key do |corpus|
        entry = formats[fmt][corpus]
        puts Kernel.format('%-<format>10s %-<corpus>14s %<documents>4d docs %<bytes>9d bytes  ' \
                           'sha256 %<sha>s',
                           format: fmt, corpus: corpus, documents: entry['documents'],
                           bytes: entry['bytes'], sha: entry['sha256'][0, 12])
      end
    end
  end

  def parse_args(argv)
    out = 'tmp/perf-corpus'
    i = 0
    while i < argv.size
      case argv[i]
      when '--out' then out = argv[i + 1]
                        i += 1
      else raise ArgumentError, "unknown argument: #{argv[i]}"
      end
      i += 1
    end
    File.expand_path(out, REPO_ROOT)
  end

  def git_commit
    sha = `git -C #{REPO_ROOT} rev-parse HEAD 2>/dev/null`.strip
    sha.empty? ? nil : sha
  rescue StandardError
    nil
  end

  def canonical(value)
    case value
    when Hash then value.keys.sort.to_h { |k| [k, canonical(value[k])] }
    else value
    end.then { |v| JSON.generate(v) }
  end

  def fixture_files(format)
    config = YAML.safe_load_file(CORPUS_CONFIG)
    globs = config[format] || []
    globs.flat_map { |glob| Dir[File.join(REPO_ROOT, glob)] }.uniq.select { |f| File.file?(f) }.sort
  end

  def vector_files(format)
    root = File.join(VECTORS_ROOT, format, 'hub')
    Dir[File.join(root, '**', '*.input')].select { |f| File.file?(f) }.sort
  end

  def flat_name(relative)
    relative.gsub('/', '__')
  end

  def materialise_fixtures(format, out)
    dest = File.join(out, format, 'fixtures')
    FileUtils.mkdir_p(dest)
    entries = fixture_files(format).map do |path|
      relative = path.delete_prefix("#{REPO_ROOT}/")
      name = flat_name(relative)
      FileUtils.cp(path, File.join(dest, name))
      name
    end
    summary(dest, entries)
  end

  def materialise_vectors(format, out)
    dest = File.join(out, format, 'vectors')
    FileUtils.mkdir_p(dest)
    root = File.join(VECTORS_ROOT, format, 'hub')
    entries = vector_files(format).map do |path|
      relative = path.delete_prefix("#{root}/")
      name = flat_name(relative)
      FileUtils.cp(path, File.join(dest, name))
      name
    end
    summary(dest, entries)
  end

  def materialise_synthetic(format, out)
    dest = File.join(out, format, 'synthetic-1mb')
    FileUtils.mkdir_p(dest)
    name = format == 'asciidoc' ? 'synthetic-1mb.adoc' : 'synthetic-1mb.md'
    path = File.join(dest, name)
    text = format == 'asciidoc' ? Synthetic.asciidoc : Synthetic.markdown
    File.write(path, text)
    summary(dest, [name])
  end

  def summary(dir, names)
    digests = names.sort.map do |name|
      sha = Digest::SHA256.file(File.join(dir, name)).hexdigest
      [name, sha]
    end
    digest = Digest::SHA256.hexdigest(digests.map { |name, sha| "#{name}\0#{sha}\n" }.join)
    bytes = names.sum { |name| File.size(File.join(dir, name)) }
    {
      'documents' => names.size,
      'bytes' => bytes,
      'sha256' => digest,
      'names' => names.sort
    }
  end

  # Deterministic synthetic document generator. Uses an explicit linear
  # congruential generator rather than Kernel#rand so the bytes do not depend
  # on the Ruby version that materialised the corpus.
  module Synthetic
    TARGET = SYNTHETIC_TARGET_BYTES
    SEED = 0x5eed673

    WORDS = %w[
      document model section paragraph clause term definition reference
      adapter parser serializer transform grammar artifact vector ledger
      boundary contract fixture corpus measure throughput regression
      canonical superset fidelity seal wax press matrix runtimes
    ].freeze

    class Lcg
      def initialize(seed = SEED)
        @state = seed & 0x7fffffff
      end

      def next_int(bound)
        @state = ((@state * 1_103_515_245) + 12_345) & 0x7fffffff
        @state % bound
      end

      def pick(list)
        list[next_int(list.size)]
      end
    end

    module_function

    def sentence(rng, count = 8)
      "#{Array.new(count) { rng.pick(WORDS) }.join(' ').capitalize}."
    end

    def asciidoc
      rng = Lcg.new
      out = +"= Performance Ledger Synthetic Corpus\n"
      out << "Author Name <author@example.org>\n"
      out << ":description: Deterministic ~1 MiB synthetic AsciiDoc document\n"
      out << ":doctype: article\n\n"
      section = 0
      while out.bytesize < TARGET
        section += 1
        level = (section % 7).zero? ? '==' : '==='
        out << "#{level} Section #{section}\n\n"
        3.times { out << "#{sentence(rng, 20)} #{sentence(rng, 14)}\n\n" }
        out << "* #{sentence(rng, 4)}"
        out << "\n* #{sentence(rng, 5)} *#{rng.pick(WORDS)}*"
        out << "\n* `#{rng.pick(WORDS)}_#{section}` and #{sentence(rng, 3)}\n\n"
        out << ".#{sentence(rng, 4)}\n"
        3.times { |i| out << "#{i + 1}. #{sentence(rng, 5)}\n" }
        out << "\n[source,ruby]\n----\ndef #{rng.pick(WORDS)}_#{section}(value)\n  value.to_s\nend\n----\n\n"
        out << "NOTE: #{sentence(rng, 12)}\n\n"
        out << "|===\n| Key | Value\n\n| #{rng.pick(WORDS)} | #{sentence(rng, 3)}\n" \
               "| #{rng.pick(WORDS)} | #{sentence(rng, 4)}\n|===\n\n"
        out << "> #{sentence(rng, 9)}\n\n"
      end
      out
    end

    def markdown
      rng = Lcg.new
      out = +"# Performance Ledger Synthetic Corpus\n\n"
      out << "Deterministic ~1 MiB synthetic Markdown document.\n\n"
      section = 0
      while out.bytesize < TARGET
        section += 1
        out << "## Section #{section}\n\n"
        3.times do
          out << "#{sentence(rng, 18)} **#{rng.pick(WORDS)}** and *#{rng.pick(WORDS)}* " \
                 "with [`#{rng.pick(WORDS)}`](https://example.org/#{section}). #{sentence(rng, 12)}\n\n"
        end
        out << "- #{sentence(rng, 4)}\n- #{sentence(rng, 5)} `#{rng.pick(WORDS)}_#{section}`\n" \
               "- #{sentence(rng, 3)}\n\n"
        out << "1. #{sentence(rng, 5)}\n2. #{sentence(rng, 4)}\n3. #{sentence(rng, 6)}\n\n"
        out << "```ruby\ndef #{rng.pick(WORDS)}_#{section}(value)\n  value.to_s\nend\n```\n\n"
        out << "> #{sentence(rng, 10)}\n\n"
        out << "| Key | Value |\n| --- | --- |\n| #{rng.pick(WORDS)} | #{sentence(rng, 3)} |\n" \
               "| #{rng.pick(WORDS)} | #{sentence(rng, 4)} |\n\n"
      end
      out
    end
  end
end

PerfCorpus.main(ARGV) if $PROGRAM_NAME == __FILE__
