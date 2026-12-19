# frozen_string_literal: true

# Regenerates the expected fixtures for the Rust AsciiDoc serializer /
# FromCoreModel parity tests:
#
#   adoc_from_core_expected.json    relative vector path -> Ruby
#                                   FromCoreModel format-model wire JSON
#   adoc_serializer_expected.json   relative vector path -> Ruby to_adoc
#                                   text for the sealed format-model JSON
#   adoc_roundtrip_expected.json    relative vector path -> Ruby
#                                   AsciiDoc.serialize(parse(input)) text
#
# Run from the repository root:
#   bundle exec ruby rust/ceradoc-rs/tests/fixtures/generate_adoc_serialize_parity.rb

ENV['CERADOC_NATIVE'] = '0'

require 'json'

$LOAD_PATH.unshift 'ceradoc/lib'
require 'ceradoc'

M = Ceradoc::AsciiDoc::Model
HUB_ROOT = 'roundtrip/vectors/asciidoc/hub'
FORMAT_ROOT = 'roundtrip/vectors/asciidoc/format-model'
OUT_DIR = File.expand_path(__dir__)

# Tolerant model -> wire JSON encoder. Mirrors the generated key_value
# mapping rules (DataSerialization.rule_options) while skipping the
# lutaml type validation that raises on table cells whose content is a
# String (a shape FromCoreModel itself produces).
def attribute_options(attr)
  options = {}
  model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
  if model_typed && !attr.collection?
    options[:render_nil] = true
  else
    options[:render_empty] = true
    options[:render_nil] = true if !attr.collection? && attr.options.key?(:default)
  end
  options[:render_default] = true unless model_typed && !attr.collection?
  options
end

def encode_model(model)
  klass = model.class
  out = { 'model' => klass.name.delete_prefix('Ceradoc::AsciiDoc::Model::') }
  using_default = model.instance_variable_get(:@using_default) || {}
  klass.attributes.each_key do |name|
    next if name == :model_type

    attr = klass.attributes[name]
    options = attribute_options(attr)
    next if options.fetch(:render_default, false) == false && using_default[name] == true

    value = model.public_send(name)
    if value.nil?
      out[name.to_s] = nil if options[:render_nil]
      next
    end
    if value.is_a?(Array)
      if value.empty?
        out[name.to_s] = [] if options[:render_empty]
      else
        out[name.to_s] = value.map { |item| encode_value(item) }
      end
    else
      out[name.to_s] = encode_value(value)
    end
  end
  out
end

def encode_value(value)
  case value
  when Ceradoc::AsciiDoc::Model::Base then encode_model(value)
  when Array then value.map { |item| encode_value(item) }
  when Hash then value.to_h { |k, v| [k.to_s, encode_value(v)] }
  else value
  end
end

def vectors(root, ext)
  Dir["#{root}/**/*#{ext}"].sort.map do |path|
    [path.delete_prefix("#{root}/").delete_suffix(ext), path]
  end
end

# 1. FromCoreModel expected format-model JSON (hub inputs).
from_core = {}
vectors(HUB_ROOT, '.input').each do |rel, path|
  core = Ceradoc.parse(File.read(path), format: :asciidoc)
  model = Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(core)
  encoded = encode_model(model)
  begin
    actual = JSON.parse(model.to_json)
    unless actual == encoded
      raise "tolerant encoder diverges from lutaml to_json for #{rel}"
    end
  rescue Lutaml::Model::IncorrectModelError
    # Table cells with String content cannot pass lutaml validation;
    # the tolerant encoder is the expected shape.
  end
  from_core[rel] = encoded
end

# 2. Serializer expected text (sealed format-model JSON inputs).
serializer = {}
vectors(FORMAT_ROOT, '.json').each do |rel, path|
  model = Ceradoc::Native::Materializer.from_json('adoc', File.read(path))
  serializer[rel] = model.to_adoc
end

# 3. Full round-trip expected text (hub inputs).
roundtrip = {}
vectors(HUB_ROOT, '.input').each do |rel, path|
  core = Ceradoc.parse(File.read(path), format: :asciidoc)
  roundtrip[rel] = Ceradoc::AsciiDoc.serialize(core)
end

File.write(File.join(OUT_DIR, 'adoc_from_core_expected.json'), JSON.generate(from_core))
File.write(File.join(OUT_DIR, 'adoc_serializer_expected.json'), JSON.generate(serializer))
File.write(File.join(OUT_DIR, 'adoc_roundtrip_expected.json'), JSON.generate(roundtrip))
puts "adoc_serialize_parity: from_core=#{from_core.size} serializer=#{serializer.size} roundtrip=#{roundtrip.size}"
