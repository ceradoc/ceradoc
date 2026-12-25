#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for an installed ceradoc gem. Runs AFTER `gem install`,
# never from the source tree: verifies the precompiled native engine loads
# and matches the pure-Ruby lane (REQUIRE_NATIVE=1 turns a missing native
# backend, or a ride on the FFI fallback, into a failure).
# REQUIRE_VERSIONED_NATIVE=1 additionally requires the loaded extension to
# be the per-Ruby-ABI binary the platform gem ships for the running Ruby.
require 'json'

def fail!(message)
  warn "FAIL: #{message}"
  exit 1
end

puts 'Test 1: Loading ceradoc...'
begin
  require 'ceradoc'
  require 'ceradoc/asciidoc'
  require 'ceradoc/markdown'
  puts '  PASS: ceradoc loaded'
rescue LoadError => e
  fail!("could not load ceradoc: #{e.message}")
end

puts 'Test 2: Native engine availability...'
native = Ceradoc::Native.available?
backend = Ceradoc::Native.extension
# `available?` is true for both backends: the magnus/rb-sys extension
# (::CeradocNative, what the platform gems ship) and the Fiddle fallback
# over libceradoc (Ceradoc::Native::Ffi). A smoke that only checks
# `available?` passes on the fallback, so name the backend and require
# the shipped one.
magnus = defined?(CeradocNative) && backend.equal?(CeradocNative)
native_feature = $LOADED_FEATURES.grep(/ceradoc_native\.(?:so|bundle|dll)\z/).first
puts "  backend: #{magnus ? 'magnus (CeradocNative)' : backend&.class || 'none'}"
puts "  extension: #{native_feature || 'none'}"
if ENV['REQUIRE_NATIVE'] == '1'
  fail!('native extension not available but REQUIRE_NATIVE=1') unless native
  fail!('native lane is the Fiddle FFI fallback, not the magnus extension') unless magnus
end
fail!('native extension not available on this platform') unless native

if ENV['REQUIRE_VERSIONED_NATIVE'] == '1'
  # Platform gems carry one binary per Ruby ABI at
  # lib/ceradoc/<major.minor>/ceradoc_native.<dlext>. Prove the running
  # Ruby's own binary is the one that loaded, not a neighbouring ABI's.
  abi = RUBY_VERSION.split('.').take(2).join('.')
  expected = "ceradoc/#{abi}/"
  fail!("loaded #{native_feature || 'no'} extension, expected the #{expected} binary") unless native_feature&.include?(expected)
  puts "  PASS: per-ABI #{abi} extension loaded"
end

input = <<~ADOC
  = Installed Gem Smoke

  Paragraph with *emphasis*.

  == Section

  * one
  * two
ADOC

puts 'Test 3: Native AsciiDoc parse matches the pure-Ruby lane...'
native_doc = Ceradoc::AsciiDoc.parse(input)
ruby_doc = Ceradoc::AsciiDoc.parse(input, native: false)
fail!('AsciiDoc native parse diverged from pure-Ruby') unless native_doc.to_json == ruby_doc.to_json
puts '  PASS: parse parity'

core = Ceradoc::AsciiDoc.parse_to_core(input)
ruby_core = Ceradoc::AsciiDoc.parse_to_core(input, native: false)
fail!('AsciiDoc native parse_to_core diverged from pure-Ruby') unless core.to_json == ruby_core.to_json
puts '  PASS: parse_to_core parity'

out = Ceradoc::AsciiDoc.serialize(core)
fail!('empty AsciiDoc serialization') if out.strip.empty?
puts "  PASS: serialize (#{out.bytesize} bytes)"

puts 'Test 4: Native Markdown parse + serialize...'
markdown = "# Title\n\nhello *world*\n"
doc = Ceradoc::Markdown.parse(markdown)
fail!('unexpected Markdown document class') unless doc.is_a?(Ceradoc::Markdown::Document)
serialized = Ceradoc::Markdown.serialize(doc)
fail!("unexpected Markdown serialization: #{serialized.inspect}") unless serialized.include?('hello *world*')
puts '  PASS: Markdown parse + serialize'

puts 'Test 5: Bytes-to-bytes convert fast path...'
converted = Ceradoc.convert(input, from: :asciidoc, to: :markdown)
fail!('empty convert output') if converted.to_s.strip.empty?
puts "  PASS: convert -> Markdown (#{converted.bytesize} bytes)"

puts 'All installed-gem smoke tests passed.'
