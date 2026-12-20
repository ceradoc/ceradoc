# frozen_string_literal: true

require 'spec_helper'

# Packaging regression (#438): the gemspec glob shipped only *.rb, so every
# Liquid template and runtime CSS/JS asset was dropped from published gems.
# From an installed gem, Static rendering silently fell back to inspect
# strings — no exception, green pipelines, unusable output. These specs
# evaluate the gemspec itself so the packaged file set is under test.
RSpec.describe 'ceradoc packaging' do
  gem_root = File.expand_path('../../../../ceradoc', __dir__)
  gemspec_path = File.join(gem_root, 'ceradoc.gemspec')

  def packaged_files(gemspec_path)
    # Gem::Specification.load returns nil under bundler's patched
    # Specification integration; plain eval returns the built spec.
    eval(File.read(gemspec_path), binding, gemspec_path).files # rubocop:disable Security/Eval
  end

  it 'packages the Liquid layouts and core-model templates' do
    files = packaged_files(gemspec_path)

    expect(files).to include('lib/ceradoc/html/templates/layouts/default.liquid')
    expect(files).to include('lib/ceradoc/html/templates/core_model/section.liquid')
  end

  it 'packages every runtime asset under templates/ and assets/' do
    files = packaged_files(gemspec_path)
    assets = Dir.chdir(gem_root) do
      Dir['lib/ceradoc/html/templates/**/*.liquid'] +
        Dir['lib/ceradoc/html/assets/**/*'].select { |p| File.file?(p) }
    end

    missing = assets - files
    expect(missing).to eq([]), "gemspec omits runtime assets: #{missing.join(', ')}"
  end

  it 'packages the sealed grammar artifacts and the native binding entry point' do
    files = packaged_files(gemspec_path)
    %w[
      grammar/ceradoc-adoc.parg
      grammar/ceradoc-adoc.artifact.json
      grammar/ceradoc-adoc.bindings.yml
      grammar/ceradoc-adoc.correspondences.yml
      grammar/ceradoc-markdown.parg
      grammar/ceradoc-markdown.artifact.json
      grammar/ceradoc-markdown.bindings.yml
      grammar/ceradoc-markdown.correspondences.yml
      lib/ceradoc/native.rb
    ].each { |path| expect(files).to include(path) }
  end

  it 'packages the Rust engine sources and the extension build entry point' do
    files = packaged_files(gemspec_path)
    %w[
      Cargo.toml
      Cargo.lock
      ext/ceradoc_native/Cargo.toml
      ext/ceradoc_native/extconf.rb
      ext/ceradoc_native/build.rs
      ext/ceradoc_rs/Cargo.toml
      ext/ceradoc_rs/src/lib.rs
      ext/ceradoc_rs/schema/model_schema.json
    ].each { |path| expect(files).to include(path) }

    expect(files.grep(%r{\Aext/ceradoc_rs/tests/})).to be_empty
    expect(files.grep(/\.(bundle|so|dylib|dll)\z/)).to be_empty
  end

  it 'packages every library Ruby file' do
    files = packaged_files(gemspec_path)
    missing = Dir.chdir(gem_root) { Dir['lib/**/*.rb'] } - files
    expect(missing).to eq([]), "gemspec omits library files: #{missing.join(', ')}"
  end

  it 'ships a populated default template directory' do
    expect(Dir[File.join(Ceradoc::Html::TemplateLocator::DEFAULT_TEMPLATE_DIR, '*.liquid')])
      .not_to be_empty
  end
end
