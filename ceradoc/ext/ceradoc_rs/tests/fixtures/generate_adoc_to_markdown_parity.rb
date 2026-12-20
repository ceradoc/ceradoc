# frozen_string_literal: true

# Regenerates the AsciiDoc → Markdown conversion parity fixture (#542):
# the Ruby `Ceradoc.convert(input, from: :asciidoc, to: :markdown)` text
# for every sealed AsciiDoc hub vector input. Run from the repo root:
#   bundle exec ruby ceradoc/ext/ceradoc_rs/tests/fixtures/generate_adoc_to_markdown_parity.rb

require 'json'

$LOAD_PATH.unshift 'ceradoc/lib'
require 'ceradoc'

root = File.expand_path('../../../../../roundtrip/vectors/asciidoc/hub', __dir__)
vectors = Dir.glob(File.join(root, '**/*.json'))
out = vectors.to_h do |json_path|
  rel = json_path.delete_prefix("#{root}/").delete_suffix('.json')
  input_path = "#{json_path.delete_suffix('.json')}.input"
  expected = Ceradoc.convert(File.read(input_path), from: :asciidoc, to: :markdown)
  [rel, expected]
end
fixture = File.expand_path('adoc_to_markdown_expected.json', __dir__)
File.write(fixture, "#{JSON.pretty_generate(out)}\n")
puts "wrote #{fixture} (#{out.size} vectors)"
