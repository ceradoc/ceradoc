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
#     the newest rb_sys depends on rake-compiler-dock >= 1.13 (rake-compiler-dock
#     1.13.0 shipped 2026-12-26 and bakes Ruby 4.1.0 final, but rb_sys 0.9.130
#     still pins "= 1.12.0"). The rbsys platform images also publish only the
#     moving docker-rake-compiler-dock-1.13 tag (the 1.13.0.rc1 image) and no
#     stable docker-rake-compiler-dock-1.13.0 tag yet, so the override stays
#     until both constraints move.
#     Upstream tracker: rake-compiler/rake-compiler-dock#222 (image PR #226,
#     release v1.13.0).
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
    action: 'Once rb_sys allows rake-compiler-dock >= 1.13 and the rbsys platform images ' \
            'publish a stable docker-rake-compiler-dock-1.13.0 tag, drop RUBY_CC_VERSION ' \
            'and the tag override from gem-build.yml and release.yml; let rb_sys pick the ' \
            'image and the ruby set, then rebuild (rake-compiler-dock#222).'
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

facts = [dock_fact, windows_fact]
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
