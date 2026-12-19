# frozen_string_literal: true

ceradoc_version_file = File.expand_path('../ceradoc/lib/ceradoc/version.rb', __dir__)
ceradoc_major = File.read(ceradoc_version_file)[/VERSION = '([^']+)'/, 1].split('.').first
mirror_version_file = File.expand_path('../ceradoc/lib/ceradoc/mirror/version.rb', __dir__)
mirror_version = File.read(mirror_version_file)[/VERSION = '([^']+)'/, 1]

Gem::Specification.new do |spec|
  spec.name = 'ceradoc-mirror'
  spec.version = mirror_version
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
  spec.add_dependency 'ceradoc', "~> #{ceradoc_major}.0"
end
