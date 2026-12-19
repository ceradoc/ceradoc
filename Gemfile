# frozen_string_literal: true

source 'https://rubygems.org'

# Load all monorepo gems
gem 'ceradoc', path: './ceradoc'
gem 'ceradoc-adoc', path: './ceradoc-adoc'
gem 'ceradoc-docx', path: './ceradoc-docx'
gem 'ceradoc-html', path: './ceradoc-html'
gem 'ceradoc-markdown', path: './ceradoc-markdown'
gem 'ceradoc-mirror', path: './ceradoc-mirror'

gem 'lutaml', '~> 0.12.20'
gem 'lutaml-xsd'

# In-house parsing engines (roadmap: TODO.inhouseparsing/)
gem 'leptris', '~> 1.10.3'
gem 'parsanol', '~> 1.8'
gem 'rake'

# Local dev: use in-tree uniword source when present (themes/office_theme.xml
# and other data files only ship from a local checkout until next release).
uniword_path = File.expand_path('../uniword', __dir__)
gem 'uniword', path: uniword_path if File.directory?(uniword_path)

group :doc do
  gem 'redcarpet'
end

group :development do
  gem 'irb'
  gem 'pry'
end

group :test do
  gem 'benchmark'
  gem 'bundler-audit'
  gem 'codeclimate-test-reporter'
  # C ABI fallback for Ceradoc::Native loads through Fiddle (a bundled
  # gem, not a default gem, since Ruby 4.0).
  gem 'fiddle'
  gem 'rspec'
  gem 'rspec-its'
  gem 'simplecov'
end

group :rubocop do
  gem 'rubocop', '~> 1.75.2', require: false
  gem 'rubocop-packaging'
  gem 'rubocop-performance'
  gem 'rubocop-rake'
  gem 'rubocop-rspec'
end

# gem "parallel_tests"
# gem "stackprof"

# For Ruby 3.5
gem 'logger'
gem 'reline'

# Local development gemfile
begin
  local_gemfile = File.expand_path('Gemfile.local', __dir__)
  if File.exist?(local_gemfile)
    warn "Gemfile: Loading local Gemfile at: #{local_gemfile}"
    eval_gemfile(local_gemfile)
  end
rescue StandardError => e
  warn "Error loading local Gemfile: #{e.message}"
end
