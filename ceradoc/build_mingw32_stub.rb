# frozen_string_literal: true

require 'rubygems/package'

# Builds the lib-only x64-mingw32 platform stub (see gem-build.yml /
# release.yml for why a native legacy-MinGW gem cannot exist for this
# gem's Ruby floor): installing it uses the pure-Ruby engine lane.
spec = Gem::Specification.load('ceradoc.gemspec')
spec.platform = Gem::Platform.new('x64-mingw32')
spec.extensions = []
spec.files = spec.files.reject { |f| f.start_with?('ext/') }
Gem::Package.build(spec)
