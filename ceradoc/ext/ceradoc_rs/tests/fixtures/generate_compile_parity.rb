# frozen_string_literal: true

# Regenerates the Rust PARG compile/seal parity fixture (#541): the
# Ruby compiler's source_hash + semantics_hash for both sealed `.parg`
# sources. Run from the repository root:
#   bundle exec ruby ceradoc/ext/ceradoc_rs/tests/fixtures/generate_compile_parity.rb

require 'json'

$LOAD_PATH.unshift 'ceradoc/lib'
require 'ceradoc'
require 'ceradoc/asciidoc'
require 'ceradoc/markdown'

def compile_identity(source)
  envelope = JSON.parse(source)
  {
    'source_hash' => envelope['source_hash'],
    'semantics_hash' => envelope['semantics_hash'],
    'checksum' => envelope['checksum']
  }
end

out = {
  'compiler' => "parsanol-ruby #{Gem.loaded_specs['parsanol'].version}",
  'asciidoc' => compile_identity(Ceradoc::AsciiDoc::Parser::GrammarBackend.compile_source),
  'markdown' => compile_identity(Ceradoc::Markdown::Parser::Grammar.compile_source)
}
path = File.expand_path('compile_parity.json', __dir__)
File.write(path, "#{JSON.pretty_generate(out)}\n")
puts "compile parity fixture written to #{path}"
