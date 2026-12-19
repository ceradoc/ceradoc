# frozen_string_literal: true

ceradoc_version_file = File.expand_path('../ceradoc/lib/ceradoc/version.rb', __dir__)
ceradoc_major = File.read(ceradoc_version_file)[/VERSION = '([^']+)'/, 1].split('.').first
markdown_version_file = File.expand_path('../ceradoc/lib/ceradoc/markdown/version.rb', __dir__)
markdown_version = File.read(markdown_version_file)[/VERSION = '([^']+)'/, 1]

Gem::Specification.new do |spec|
  spec.name = 'ceradoc-markdown'
  spec.version = markdown_version
  spec.authors = ['Ribose Inc.']
  spec.email = ['open.source@ribose.com']
  spec.summary = 'Markdown support for Ceradoc (deprecated shim)'
  spec.description = 'Deprecated: this functionality now ships in the ceradoc gem. Install ceradoc instead.'
  spec.homepage = 'https://github.com/ceradoc/ceradoc'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3.0'
  spec.metadata['rubygems_mfa_required'] = 'true'
  spec.files = Dir['lib/**/*']
  spec.require_paths = ['lib']
  spec.add_dependency 'ceradoc', "~> #{ceradoc_major}.0"
end
