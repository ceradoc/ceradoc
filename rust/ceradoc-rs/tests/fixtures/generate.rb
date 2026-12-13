# frozen_string_literal: true

# Regenerates the cross-runtime parity fixtures (#390): the Ruby
# GrammarBackend raw capture tree (slices normalized to strings) for
# each named input. Run from the repository root:
#   bundle exec ruby rust/ceradoc-rs/tests/fixtures/generate.rb

require 'json'

$LOAD_PATH.unshift 'ceradoc/lib', 'ceradoc-adoc/lib'
require 'ceradoc'
require 'ceradoc/asciidoc'
require 'ceradoc/asciidoc/parser'
require 'parsanol'

def normalize(obj)
  case obj
  when Parsanol::Slice then obj.to_s
  when Hash then obj.to_h { |k, v| [k.to_s, normalize(v)] }
  when Array then obj.map { |v| normalize(v) }
  else obj
  end
end

dir = File.expand_path(__dir__)
vectors = File.expand_path('../..', __dir__) + '/../../roundtrip/vectors/asciidoc'

# The full-vector parity set (#390): every sealed adoc vector input —
# the handcrafted trio plus the whole hub and format-model corpus.
inputs = {
  'simple-section' => "= Doc\n\n== Section\n\nbody text\n",
  'inline-markup' => "A *bold* and _italic_ line.\n",
  'list' => ". one\n. two\n"
}
Dir[vectors + '/**/*.input'].sort.each do |path|
  name = path.delete_prefix(vectors + '/').delete_suffix('.input').gsub('/', '__')
  inputs[name] = File.read(path)
end

inputs.each do |name, input|
  raw = Ceradoc::AsciiDoc::Parser::GrammarBackend.parse(input)
  File.write(File.join(dir, "#{name}.input.adoc"), input)
  File.write(File.join(dir, "#{name}.raw.json"), JSON.pretty_generate(normalize(raw)))
end
puts "fixtures: #{inputs.size} written to #{dir}"
