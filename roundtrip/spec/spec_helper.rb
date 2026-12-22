# frozen_string_literal: true

require 'bundler/setup'
$LOAD_PATH.unshift File.expand_path('../lib', __dir__)
require 'ceradoc/roundtrip'
require_relative 'support/cross_format_pollution'

# Sealed vectors are libyaml/Psych-canonical bytes. The yeptris native
# emitter can drift in spelling (0.6.116 writes the leading-space literal
# block header as |-2 where libyaml writes |2-), so the parity harness stays
# on the standard adapter for deterministic byte equality.
Lutaml::Model::Config.yaml_adapter = Lutaml::Yaml::Adapter::StandardAdapter

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = :expect }
  config.disable_monkey_patching!
  config.order = :defined
end
