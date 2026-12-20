# frozen_string_literal: true

# Generates the sealed expected-output fixtures for the Markdown transform
# and serializer parity tests (ceradoc/ext/ceradoc_rs/tests/markdown_*_parity.rs).
#
# Run from the repository root:
#   bundle exec ruby ceradoc/ext/ceradoc_rs/tests/fixtures/generate_markdown_parity.rb
#
# Outputs (next to this script):
#   markdown_serialized.json  — relative vector path -> Ruby serialized text
#   markdown_from_core.json   — relative vector path -> Ruby FromCoreModel
#                               format-model wire JSON (structurally)
#
# The FromCoreModel result is encoded with a tolerant walk over the Markdown
# model attributes because Ruby's lutaml serializer refuses to emit a model
# whose polymorphic children collection carries the raw strings that
# FromCoreModel itself produces for TextContent children (63 vectors). The
# tolerant encoder matches Ruby's own to_json byte-for-byte on every vector
# where to_json succeeds (176/176), and emits the same wire shape otherwise.

require 'json'
require 'ceradoc'

FIXTURE_DIR = __dir__
REPO_ROOT = File.expand_path('../../../../..', __dir__)
VECTOR_ROOT = File.join(REPO_ROOT, 'roundtrip/vectors/markdown')

def encode_markdown_wire(value)
  case value
  when nil, String, Integer, Float, TrueClass, FalseClass
    value
  when Array
    value.map { |item| encode_markdown_wire(item) }
  when Ceradoc::Markdown::Base
    out = { 'model' => value.class.name.to_s.split('::').last }
    value.class.attributes.each_key do |name|
      next if name == :model_type

      attr_value = value.public_send(name)
      next if attr_value.nil?

      out[name.to_s] = encode_markdown_wire(attr_value)
    end
    out
  else
    value.to_s
  end
end

def vector_paths(subdir)
  root = File.join(VECTOR_ROOT, subdir)
  Dir.glob(File.join(root, '**', '*.json'))
     .map { |path| path.delete_prefix("#{root}/") }
     .sort
end

serialized = {}
vector_paths('format-model').each do |rel|
  input = File.read(File.join(VECTOR_ROOT, 'format-model', rel.sub(/\.json\z/, '.input')))
  model = Ceradoc::Markdown.parse(input)
  serialized[rel] = Ceradoc::Markdown.serialize(model)
end

from_core = {}
vector_paths('hub').each do |rel|
  input = File.read(File.join(VECTOR_ROOT, 'hub', rel.sub(/\.json\z/, '.input')))
  core = Ceradoc.parse(input, format: :markdown)
  transformed = Ceradoc::Markdown::Transform::FromCoreModel.transform(core)
  from_core[rel] = encode_markdown_wire(transformed)
end

File.write(
  File.join(FIXTURE_DIR, 'markdown_serialized.json'),
  "#{JSON.pretty_generate(serialized)}\n"
)
File.write(
  File.join(FIXTURE_DIR, 'markdown_from_core.json'),
  "#{JSON.pretty_generate(from_core)}\n"
)

puts "wrote #{serialized.size} serialized vectors and #{from_core.size} from_core vectors"
