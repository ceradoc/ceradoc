# frozen_string_literal: true

require_relative '../ceradoc/lib/ceradoc/version'

Gem::Specification.new do |spec|
  spec.name = 'ceradoc-mirror'
  spec.version = Ceradoc::VERSION
  spec.authors = ['Ribose Inc.']
  spec.email = ['open.source@ribose.com']
  spec.summary = 'ProseMirror mirror format support for Ceradoc (deprecated shim)'
  spec.description = 'Deprecated: this functionality now ships in the ceradoc gem. Install ceradoc instead.'
  spec.homepage = 'https://github.com/ceradoc/ceradoc'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3.0'
  spec.metadata['rubygems_mfa_required'] = 'true'
  spec.files = Dir['lib/**/*']
  spec.require_paths = ['lib']
  spec.add_dependency 'ceradoc', "~> #{Ceradoc::VERSION.split('.').first}.0"
end
