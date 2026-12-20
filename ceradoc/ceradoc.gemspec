# frozen_string_literal: true

require_relative 'lib/ceradoc/version'

Gem::Specification.new do |spec|
  spec.name = 'ceradoc'
  spec.version = Ceradoc::VERSION
  spec.authors = ['Ribose Inc.']
  spec.email = ['open.source@ribose.com']

  spec.summary = 'Canonical Document Model and Transformation Hub'
  spec.description = 'Ceradoc provides a hub-and-spoke architecture for ' \
                     'document transformations. The CoreModel serves as the ' \
                     'canonical, format-agnostic representation, enabling ' \
                     'transformations between AsciiDoc, HTML, Markdown, and more.'
  spec.homepage = 'https://github.com/ceradoc/ceradoc'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3.0'

  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  # Run the Rust extension build on a source-gem install (precompiled
  # platform gems ship the compiled binary and never run extconf.rb).
  spec.extensions = ['ext/ceradoc_native/extconf.rb']

  # Specify which files should be added to the gem.
  # Dev-only Rust trees (tests/fixtures, examples, codegen, TS declarations,
  # Python packaging) stay out of the gem package. The gem is also built
  # inside rb-sys-dock containers, where the git index may be unavailable
  # (or blocked by safe.directory): fall back to globbing the tree.
  spec.files = Dir.chdir(__dir__) do
    tracked = `git -c safe.directory="*" ls-files -z 2>/dev/null`.split("\x0")
    if tracked.empty?
      tracked = Dir['lib/**/*', 'exe/*', 'grammar/*', 'schemas/**/*',
                    'ext/**/*', 'rakelib/**/*', 'Cargo.toml', 'Cargo.lock',
                    'Rakefile', 'Gemfile', 'build_mingw32_stub.rb',
                    'ceradoc.gemspec'].select { |path| File.file?(path) }
    end
    tracked.reject do |f|
      (f == __FILE__) ||
        f.match(%r{\A(?:(?:test|spec|features)/|\.(?:git|travis|circleci)|appveyor)}) ||
        f.match(%r{\Aext/ceradoc_rs/(?:tests|examples|codegen|ts)/}) ||
        ['ext/ceradoc_rs/pyproject.toml', 'ext/ceradoc_rs/.gitignore'].include?(f)
    end
  end
  spec.bindir = 'exe'
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  # Dependencies
  spec.add_dependency 'leptris', '~> 1.10.3'
  spec.add_dependency 'lutaml', '~> 0.12.20'
  spec.add_dependency 'marcel', '~> 2.1.0'
  spec.add_dependency 'parsanol', '~> 1.8'
  spec.add_dependency 'plurimath', '~> 0.12.18'
  spec.add_dependency 'rb_sys', '~> 0.9.39'
  spec.add_dependency 'thor', '~> 1.5'
  spec.add_dependency 'uniword', '~> 1.7'
  spec.metadata['rubygems_mfa_required'] = 'true'
end
