# frozen_string_literal: true

# Reports which Ruby 4.1 build workarounds can be dropped and, when asked to
# (RUBY_41_READINESS_ISSUE=1, set by the workflow), keeps one labelled issue
# listing exactly the ones that can. Exits non-zero only when a lookup fails,
# so a red run means the check itself broke, not that a workaround is due.
#
# The workarounds and the upstream fact each one waits on:
#
#   gem-build.yml / release.yml cross-build override
#     RUBY_CC_VERSION and the docker-rake-compiler-dock-1.13 image tag go once
#     a stable rake-compiler-dock >= 1.13 exists and the newest rb_sys depends
#     on it (rb_sys 0.9.130 pins "= 1.12.0"). Upstream tracker:
#     rake-compiler/rake-compiler-dock#222 (image PR #226, release v1.13.0).
#
#   Ceradoc::Native::UNSAFE_VERSIONED_EXTENSIONS (the darwin 4.1 binary)
#     The guard goes once rb-sys ships a Rust Ruby 4.1 stable-API
#     implementation (crates/rb-sys/src/stable_api/ruby_4_1.rs), and the
#     rebuilt darwin binary has been shown to load on Ruby 4.1. Until then the
#     extension leaves impl_rstring_len/ptr undefined and aborts on macOS.
#
#   rake.yml / ceradoc-native.yml Windows 4.1 exclusions
#     They go once ruby/setup-ruby's windows-versions.json lists a 4.1 build.

require 'json'
require 'net/http'
require 'open3'
require 'rubygems'
require 'uri'

DOCK_VERSIONS = URI('https://rubygems.org/api/v1/versions/rake-compiler-dock.json')
RB_SYS_VERSIONS = URI('https://rubygems.org/api/v1/versions/rb_sys.json')
RB_SYS_DEPS = 'https://rubygems.org/api/v2/rubygems/rb_sys/versions/%<version>s.json'
RB_SYS_STABLE_API_41 =
  'https://raw.githubusercontent.com/oxidize-rb/rb-sys/v%<version>s/crates/rb-sys/src/stable_api/ruby_4_1.rs'
SETUP_RUBY_WINDOWS =
  URI('https://raw.githubusercontent.com/ruby/setup-ruby/master/windows-versions.json')
DOCK_WITH_RUBY_41 = Gem::Version.new('1.13.0')
LABEL = 'ruby-41-readiness'
USER_AGENT = 'ceradoc-ruby build-workflow readiness check'

# One upstream fact and the workaround it retires.
Fact = Struct.new(:name, :ready, :state, :action, keyword_init: true)

def get(uri)
  response = Net::HTTP.get_response(uri, { 'User-Agent' => USER_AGENT })
  abort "#{uri} returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)

  response.body
end

def get_json(uri)
  JSON.parse(get(uri))
end

def newest_stable(versions)
  versions.reject { |entry| entry['prerelease'] }
          .map { |entry| Gem::Version.new(entry['number']) }
          .max
end

def url_exists?(url)
  uri = URI(url)
  request = Net::HTTP::Head.new(uri)
  request['User-Agent'] = USER_AGENT
  Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(request) }
           .is_a?(Net::HTTPSuccess)
end

def gh(*args)
  out, err, status = Open3.capture3({ 'GH_TOKEN' => ENV.fetch('GH_TOKEN') }, 'gh', *args)
  abort "gh #{args.first} failed: #{err}" unless status.success?

  out
end

def dock_fact
  dock = newest_stable(get_json(DOCK_VERSIONS))
  rb_sys = newest_stable(get_json(RB_SYS_VERSIONS))
  dependency = get_json(URI(format(RB_SYS_DEPS, version: rb_sys)))
               .dig('dependencies', 'runtime')
               .find { |dep| dep['name'] == 'rake-compiler-dock' }
  requirement = Gem::Requirement.new(dependency.fetch('requirements'))
  ready = dock >= DOCK_WITH_RUBY_41 && requirement.satisfied_by?(dock)
  Fact.new(
    name: 'Cross-build override (RUBY_CC_VERSION + docker-rake-compiler-dock-1.13 tag)',
    ready: ready,
    state: "rake-compiler-dock #{dock} stable; rb_sys #{rb_sys} requires rake-compiler-dock " \
           "#{requirement}; 4.1 needs >= #{DOCK_WITH_RUBY_41}",
    action: 'Drop RUBY_CC_VERSION and the tag override from gem-build.yml and release.yml; ' \
            'let rb_sys pick the image and the ruby set, then rebuild (rake-compiler-dock#222).'
  )
end

def darwin_fact
  rb_sys = newest_stable(get_json(RB_SYS_VERSIONS))
  shipped = url_exists?(format(RB_SYS_STABLE_API_41, version: rb_sys))
  Fact.new(
    name: 'Darwin 4.1 native guard (Ceradoc::Native::UNSAFE_VERSIONED_EXTENSIONS)',
    ready: shipped,
    state: "rb-sys #{rb_sys} #{shipped ? 'ships' : 'has no'} crates/rb-sys/src/stable_api/ruby_4_1.rs",
    action: 'Rebuild the darwin 4.1 binaries, prove they load on Ruby 4.1 (impl_rstring_len/ptr ' \
            'defined), drop the guard and add the macOS 4.1 smoke leg.'
  )
end

def windows_fact
  listed = get_json(SETUP_RUBY_WINDOWS).keys.grep(/\A4\.1/)
  Fact.new(
    name: 'Windows 4.1 exclusions (rake.yml, ceradoc-native.yml)',
    ready: !listed.empty?,
    state: if listed.empty?
             'ruby/setup-ruby v1.350.0 ships ruby-4.1.0, but ' \
               'windows-versions.json lists no 4.1 build'
           else
             "ruby/setup-ruby windows-versions.json lists #{listed.first}"
           end,
    action: 'Remove the Windows 4.1 exclusions and run the Windows legs on 4.1.'
  )
end

facts = [dock_fact, darwin_fact, windows_fact]
ready = facts.select(&:ready)

report = +<<~HEADER
  # Ruby 4.1 build-workaround readiness

  | Workaround | Ready | Upstream state |
  |---|---|---|
HEADER
facts.each { |fact| report << "| #{fact.name} | #{fact.ready ? 'yes' : 'no'} | #{fact.state} |\n" }
ready.each { |fact| report << "\n**#{fact.name}** — #{fact.action}\n" }

puts report
File.write(ENV['GITHUB_STEP_SUMMARY'], report) if ENV['GITHUB_STEP_SUMMARY']

exit unless ENV['RUBY_41_READINESS_ISSUE'] == '1'

repo = ENV.fetch('GITHUB_REPOSITORY')
gh('label', 'create', LABEL, '--repo', repo, '--force', '--color', '5319e7',
   '--description', 'A Ruby 4.1 build workaround can be dropped')
open_issue = gh('issue', 'list', '--repo', repo, '--label', LABEL, '--state', 'open',
                '--json', 'number', '--jq', '.[0].number').strip

if ready.empty?
  if open_issue != ''
    gh('issue', 'close', open_issue, '--repo', repo,
       '--comment', 'No Ruby 4.1 build workaround is ready to drop; re-opened by the daily check.')
  end
  exit
end

title = "Ruby 4.1 build workarounds ready to drop: #{ready.map(&:name).join(', ')}"
body_path = '/tmp/ruby-41-readiness.md'
File.write(body_path, "#{report}\n\nOpened by `.github/workflows/ruby-41-readiness.yml`.\n")
if open_issue == ''
  gh('issue', 'create', '--repo', repo, '--title', title, '--body-file', body_path,
     '--label', LABEL)
else
  gh('issue', 'edit', open_issue, '--repo', repo, '--title', title, '--body-file', body_path)
end
