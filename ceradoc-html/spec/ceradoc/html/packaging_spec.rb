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

  it 'ships a populated default template directory' do
    expect(Dir[File.join(Ceradoc::Html::TemplateLocator::DEFAULT_TEMPLATE_DIR, '*.liquid')])
      .not_to be_empty
  end
end
