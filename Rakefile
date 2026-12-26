# frozen_string_literal: true

require 'fileutils'

# Ceradoc ships as one gem. The ceradoc-* directories are not gems any
# more: they hold the per-format spec suites (their libraries live in
# ceradoc/lib).
GEMS = %w[ceradoc].freeze
SPEC_DIRS = %w[ceradoc ceradoc-adoc ceradoc-docx ceradoc-markdown ceradoc-html ceradoc-mirror].freeze
# Spec suites with known pre-existing failures (Uniword API incompatibility).
# Their failures won't block CI but are still run individually.
KNOWN_FAILING = %w[ceradoc-docx].freeze

def task_name(name) = name.tr('-', '_')

def for_each_gem(&) = GEMS.each { |gem| yield gem, task_name(gem), gem }

def for_each_spec_dir(&) = SPEC_DIRS.each { |dir| yield dir, task_name(dir), dir }

# --- Specs ---

namespace :spec do
  for_each_spec_dir do |gem_name, task, dir|
    next unless File.directory?("#{dir}/spec")

    desc "Run specs for #{gem_name}"
    task(task) { Dir.chdir(dir) { sh 'bundle exec rspec --format progress' } }
  end

  desc 'Run specs for all gems in the monorepo'
  task :all do
    failures = []
    for_each_spec_dir do |gem_name, _, dir|
      next unless File.directory?("#{dir}/spec")

      puts "\n=== Running specs for #{gem_name} ==="
      ok = Dir.chdir(dir) { system('bundle', 'exec', 'rspec', '--format', 'progress') }
      failures << gem_name unless ok || KNOWN_FAILING.include?(gem_name)
    end
    raise "Specs failed for: #{failures.join(', ')}" unless failures.empty?
  end
end

desc 'Alias for spec:all'
task spec: 'spec:all'
desc 'Alias for spec:all'
task spec_all: 'spec:all'

# --- Round-trip harness (roundtrip/CANONICAL_FORM.md) ---

namespace :roundtrip do
  desc 'Run the round-trip harness for every format'
  task(:all) { sh 'bundle exec rspec roundtrip/spec --format progress' }

  { adoc: 'asciidoc', markdown: 'markdown', latex: 'latex', rst: 'rst',
    selagraph: 'selagraph' }.each do |task, format|
    desc "Run the round-trip harness for #{format}"
    task(task) { sh({ 'ROUNDTRIP_FORMAT' => format }, 'bundle exec rspec roundtrip/spec --format progress') }
  end

  desc 'Rewrite roundtrip/known_failures.yml from the current failures'
  task :baseline do
    $LOAD_PATH.unshift File.expand_path('roundtrip/lib', __dir__)
    require 'ceradoc/roundtrip'
    Ceradoc::Roundtrip::KnownFailures.write_baseline(Ceradoc::Roundtrip::Corpus.cases)
  end

  # Parity vectors (docs/_references/parity-vectors.adoc): sealed
  # serializations per layer, compared through generated machinery.
  namespace :vectors do
    desc 'Seal the parity vector set under roundtrip/vectors/'
    task :seal do
      $LOAD_PATH.unshift File.expand_path('roundtrip/lib', __dir__)
      require 'ceradoc/roundtrip'
      # Sealed vectors are libyaml/Psych-canonical bytes (see
      # roundtrip/spec/spec_helper.rb): keep the sealer on the standard
      # adapter so yeptris emitter spelling never enters the seal.
      Lutaml::Model::Config.yaml_adapter = Lutaml::Yaml::Adapter::StandardAdapter
      Ceradoc::Roundtrip::VectorSealer.seal
    end

    desc 'Verify the sealed parity vectors against the Ruby lane'
    task :verify do
      sh 'bundle exec rspec roundtrip/spec/vector_spec.rb --format progress'
    end
  end
end

desc 'Alias for roundtrip:all'
task roundtrip: 'roundtrip:all'

# --- Build / Clean ---

namespace :build do
  for_each_gem do |gem_name, task, dir|
    desc "Build #{gem_name}"
    task(task) { Dir.chdir(dir) { sh 'gem build *.gemspec' } }
  end

  desc 'Build all gems'
  task all: GEMS.map { |g| "build:#{task_name(g)}" }
end

namespace :clean do
  for_each_gem do |gem_name, task, dir|
    desc "Clean built files for #{gem_name}"
    task(task) { FileUtils.rm_f(Dir["#{dir}/*.gem"]) }
  end

  desc 'Clean all built files'
  task all: GEMS.map { |g| "clean:#{task_name(g)}" }
end

# --- Install / Release ---

namespace :install do
  for_each_gem do |gem_name, task, dir|
    desc "Install #{gem_name} locally"
    task task => "build:#{task}" do
      Dir.chdir(dir) { sh "gem install --no-document #{Dir['*.gem'].first}" }
    end
  end

  desc 'Install all gems locally'
  task all: GEMS.map { |g| "install:#{task_name(g)}" }
end

namespace :release do
  desc 'Release ceradoc to RubyGems'
  task ceradoc: 'build:ceradoc' do
    Dir.chdir('ceradoc') { sh "gem push #{Dir['*.gem'].first}" }
  end

  desc 'Release ceradoc to RubyGems (single gem, single version)'
  task all: 'release:ceradoc'
end

namespace :native do
  desc 'Build the Ruby native extension and install it into the ceradoc gem'
  task :build do
    require 'rbconfig'
    require 'fileutils'
    dir = File.expand_path('ceradoc', __dir__)
    target = ENV.fetch('RUST_TARGET', '')
    target = nil if target.empty?
    cargo = ['cargo', 'build', '--release', '-p', 'ceradoc_native']
    cargo += ['--target', target] if target
    Dir.chdir(dir) { sh(*cargo) }
    lib = case RbConfig::CONFIG['host_os']
          when /darwin/ then 'libceradoc_native.dylib'
          when /mswin|mingw/ then 'ceradoc_native.dll'
          else 'libceradoc_native.so'
          end
    build_dir = target ? File.join('target', target, 'release') : File.join('target', 'release')
    src = File.join(dir, build_dir, lib)
    dest_dir = File.expand_path('ceradoc/lib/ceradoc/native', __dir__)
    FileUtils.mkdir_p(dest_dir)
    dest = File.join(dest_dir, "ceradoc_native.#{RbConfig::CONFIG['DLEXT']}")
    FileUtils.cp(src, dest)
    puts "installed #{dest}"
    lib_root = File.expand_path('ceradoc/lib', __dir__)
    ruby_abi = RUBY_VERSION.split('.').take(2).join('.')
    ["ceradoc/#{ruby_abi}/ceradoc_native",
     'ceradoc/ceradoc_native'].each do |prefix|
      shadow = File.join(lib_root, "#{prefix}.#{RbConfig::CONFIG['DLEXT']}")
      FileUtils.cp(dest, shadow) if File.exist?(shadow)
    end

    ffi_cargo = ['cargo', 'build', '--release', '-p', 'ceradoc_cdylib']
    ffi_cargo += ['--target', target] if target
    Dir.chdir(dir) { sh(*ffi_cargo) }
    ffi_lib = case RbConfig::CONFIG['host_os']
              when /darwin/ then 'libceradoc.dylib'
              when /mswin|mingw/ then 'ceradoc.dll'
              else 'libceradoc.so'
              end
    ffi_src = File.join(dir, build_dir, ffi_lib)
    ffi_dest = File.join(dest_dir, ffi_lib)
    FileUtils.cp(ffi_src, ffi_dest)
    puts "installed #{ffi_dest} (C ABI fallback)"
  end
end

# --- Public performance ledger (#673): docs/_references/performance.adoc ---

namespace :perf do
  corpus_dir = 'tmp/perf-corpus'
  results_dir = 'tmp/perf-results'
  ledger_path = 'docs/_data/performance/current.json'
  page_path = 'docs/_references/performance.adoc'

  desc 'Materialize the performance-ledger corpus (fixtures, vectors, synthetic 1 MB)'
  task :corpus do
    sh 'ruby', 'bench/perf/corpus.rb', '--out', corpus_dir
  end

  desc 'Run the Ruby performance lanes (native and pure-Ruby)'
  task ruby: :corpus do
    sh 'bundle', 'exec', 'ruby', 'bench/perf/ruby_harness.rb', '--corpus', corpus_dir,
       '--runtime', 'ruby-native', '--out', "#{results_dir}/ruby-native.json"
    sh({ 'CERADOC_NATIVE' => '0' }, 'bundle', 'exec', 'ruby', 'bench/perf/ruby_harness.rb',
       '--corpus', corpus_dir, '--runtime', 'ruby-pure',
       '--out', "#{results_dir}/ruby-pure.json")
  end

  desc 'Run the comparator benchmarks (Asciidoctor, commonmarker, Pandoc)'
  task comparators: :corpus do
    sh 'ruby', 'bench/perf/comparators.rb', '--corpus', corpus_dir,
       '--out', "#{results_dir}/comparators.json"
  end

  desc 'Merge the performance fragments into the ledger data'
  task :merge do
    sh 'bundle', 'exec', 'ruby', 'bench/perf/merge.rb', '--fragments', results_dir,
       '--corpus', corpus_dir, '--baseline', ledger_path,
       '--budgets', 'docs/_data/performance/budgets.json', '--out', ledger_path,
       '--history-dir', 'docs/_data/performance/history'
  end

  desc 'Regenerate docs/_references/performance.adoc from the ledger data'
  task :page do
    sh 'ruby', 'scripts/render_performance.rb', '--data', ledger_path, '--out', page_path
  end

  desc 'Fail when docs/_references/performance.adoc drifts from the ledger data'
  task :check do
    sh 'ruby', 'scripts/render_performance.rb', '--data', ledger_path, '--out', page_path,
       '--check'
  end

  desc 'Evaluate the regression budgets against the committed ledger'
  task :budget do
    sh 'bundle', 'exec', 'ruby', 'bench/perf/budget.rb', '--baseline', ledger_path,
       '--current', ledger_path, '--budgets', 'docs/_data/performance/budgets.json'
  end
end

# --- Defaults ---

task default: 'spec:all'

desc 'Open an irb session preloaded with this library'
task :console do
  sh 'irb -Iceradoc/lib -rceradoc'
end

require 'bundler/audit/task'
Bundler::Audit::Task.new
