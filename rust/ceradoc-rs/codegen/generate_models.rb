# frozen_string_literal: true

# Generates the cross-runtime model structures from the model
# definitions (#390): walks the three lutaml-model registries
# (CoreModel, AsciiDoc::Model, Markdown) through public introspection
# and emits typed serde structs for the Rust core plus TS interfaces,
# so every runtime carries the SAME generated model layer as Ruby.
#
# Run from the repository root:
#   bundle exec ruby rust/ceradoc-rs/codegen/generate_models.rb
#
# Generated files are committed (like the sealed vectors); the Rust
# round-trip test asserts them against every sealed vector.

require 'json'
require 'erb'
require 'fileutils'

$LOAD_PATH.unshift 'ceradoc/lib'
$LOAD_PATH.unshift 'ceradoc-adoc/lib'
$LOAD_PATH.unshift 'ceradoc-markdown/lib'
require 'ceradoc'
require 'ceradoc/asciidoc'
require 'ceradoc/markdown'

CRATE_ROOT = File.expand_path('..', __dir__)
OUT_DIR = "#{CRATE_ROOT}/src/models_gen".freeze
TS_OUT = "#{CRATE_ROOT}/ts/models_gen.d.ts".freeze

SCALARS = {
  'Lutaml::Model::Type::String' => 'string',
  'Lutaml::Model::Type::Integer' => 'integer',
  'Lutaml::Model::Type::Boolean' => 'boolean',
  'Lutaml::Model::Type::Date' => 'string'
}.freeze

# A recognized attr type record.
#
# kind: :scalar | :model | :poly (discriminated any-of-layer)
#       | :poly_scalar (tag+scalar members, untagged wrapper)
#       | :passthrough (the :array pseudo-member — opaque JSON)
Attr = Struct.new(:name, :kind, :scalar, :model_wire, :collection, keyword_init: true)

LAYERS = [
  {
    id: 'core',
    wire_key: 'type',
    discriminator_attr: :type,
    registry: Ceradoc::CoreModel::TYPE_TO_CLASS.transform_values { |n| Object.const_get(n) },
    prefix: 'Core',
    root: 'DocumentElement',
    poly_marker: ->(attr, _klass) { attr.polymorphic? }
  },
  {
    id: 'adoc',
    wire_key: 'model',
    discriminator_attr: :model_type,
    registry: Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS,
    prefix: 'Adoc',
    root: 'Document',
    poly_marker: lambda { |attr, _klass|
      attr.polymorphic? || attr.options[:polymorphic].is_a?(Array)
    }
  },
  {
    id: 'md',
    wire_key: 'model',
    discriminator_attr: :model_type,
    registry: Ceradoc::Markdown::Serialization::TYPE_TO_CLASS.transform_values do |n|
      Object.const_get(n)
    end,
    prefix: 'Md',
    root: 'Document',
    poly_marker: lambda { |attr, _klass|
      attr.polymorphic? || attr.options[:polymorphic].is_a?(Array) ||
        attr.type == Ceradoc::Markdown::Base
    }
  }
].freeze

def rust_struct_name(layer, wire)
  layer[:prefix] + wire.gsub('::', '').gsub(/([a-z\d])([A-Z])/, '\1_\2').split('_').map(&:capitalize).join
end

def attr_record(attr, layer, known_wires)
  collection = attr.collection?
  poly_list = attr.options[:polymorphic]
  poly = layer[:poly_marker].call(attr, nil)

  return Attr.new(name: attr.name, kind: :passthrough, collection: collection) if poly && poly_list.is_a?(Array) && poly_list.any?(Symbol)
  return Attr.new(name: attr.name, kind: :poly_scalar, collection: collection) if poly && poly_list.is_a?(Array) && poly_list.any? { |m| SCALARS.key?(m.name.to_s) }
  return Attr.new(name: attr.name, kind: :poly, collection: collection) if poly

  type = attr.type
  type_name = type.is_a?(Class) ? type.name : type.to_s
  return Attr.new(name: attr.name, kind: :scalar, scalar: SCALARS[type_name], collection: collection) if SCALARS.key?(type_name)

  if type.is_a?(Class) && type < Lutaml::Model::Serializable
    wire = type_name.delete_prefix('Ceradoc::CoreModel::')
                    .delete_prefix('Ceradoc::AsciiDoc::Model::')
                    .delete_prefix('Ceradoc::Markdown::')
    return Attr.new(name: attr.name, kind: :model, model_wire: wire, collection: collection) if known_wires.include?(wire)
  end

  Attr.new(name: attr.name, kind: :passthrough, collection: collection)
end

def collect_layer(layer)
  known_wires = layer[:registry].keys.reject { |w| w == 'Base' }
  classes = {}
  layer[:registry].each do |wire, klass|
    next if wire == 'Base'

    attrs = klass.attributes.keys.reject { |a| a == layer[:discriminator_attr] }
    classes[wire] = attrs.map { |a| attr_record(klass.attributes[a], layer, known_wires) }
  end
  classes
end

# ---------- Rust emission ----------

RUST_SCALAR = { 'string' => 'String', 'integer' => 'i64', 'boolean' => 'bool' }.freeze

RUST_KEYWORDS = %w[type ref fn box impl use mod match move let mut const static
                   where in as break continue else for if loop return self Self
                   struct super trait unsafe while enum await dyn].freeze

def rust_field_name(name)
  RUST_KEYWORDS.include?(name.to_s) ? "r##{name}" : name.to_s
end

def rust_field_type(attr, layer)
  elem = case attr.kind
         when :scalar then RUST_SCALAR.fetch(attr.scalar, 'String')
         when :model then rust_struct_name(layer, attr.model_wire)
         when :poly then "#{layer[:prefix]}Model"
         when :poly_scalar then "#{layer[:prefix]}ScalarOrModel"
         else 'serde_json::Value'
         end
  if attr.collection
    "Option<Vec<#{elem}>>"
  elsif %i[model poly poly_scalar].include?(attr.kind)
    "Option<Box<#{elem}>>"
  else
    "Option<#{elem}>"
  end
end

def emit_rust_layer(layer, classes)
  out = +"// @generated by rust/ceradoc-rs/codegen/generate_models.rb — do not edit.\n"
  out << "// Typed model structures for the #{layer[:id]} layer (wire key #{layer[:wire_key].inspect}).\n"
  out << "#![allow(clippy::doc_markdown)]\n\n"
  out << "use serde::{Deserialize, Serialize};\n\n"

  classes.keys.sort.each do |wire|
    struct = rust_struct_name(layer, wire)
    out << "#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]\n"
    out << "#[serde(rename = #{wire.inspect})]\n"
    out << "pub struct #{struct} {\n"
    classes[wire].each do |attr|
      out << "    #[serde(default)]\n"
      field = rust_field_name(attr.name)
      out << "    #[serde(rename = #{attr.name.to_s.inspect})]\n" if field != attr.name.to_s
      out << "    pub #{field}: #{rust_field_type(attr, layer)},\n"
    end
    out << "}\n\n"
  end

  # Scalar|model untagged wrapper for poly attrs with scalar members.
  out << "#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]\n"
  out << "#[serde(untagged)]\n"
  out << "pub enum #{layer[:prefix]}ScalarOrModel {\n"
  out << "    Text(String),\n"
  out << "    Model(Box<#{layer[:prefix]}Model>),\n"
  out << "    Sequence(Vec<#{layer[:prefix]}ScalarOrModel>),\n"
  out << "}\n\n"

  # The discriminated layer enum: every class a variant.
  out << "#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]\n"
  out << "#[serde(tag = #{layer[:wire_key].inspect})]\n"
  out << "pub enum #{layer[:prefix]}Model {\n"
  classes.keys.sort.each do |wire|
    out << "    #[serde(rename = #{wire.inspect})]\n"
    out << "    #{rust_struct_name(layer, wire)}(Box<#{rust_struct_name(layer, wire)}>),\n"
  end
  out << "}\n"
  out
end

# ---------- TS emission ----------

TS_SCALAR = { 'string' => 'string', 'integer' => 'number', 'boolean' => 'boolean' }.freeze

def ts_type(attr, layer)
  base = case attr.kind
         when :scalar then TS_SCALAR.fetch(attr.scalar, 'string')
         when :model then ts_interface_name(attr.model_wire)
         when :poly then "#{layer[:prefix]}Model"
         when :poly_scalar then "#{layer[:prefix]}ScalarOrModel"
         else 'unknown'
         end
  attr.collection ? "#{base}[]" : base
end

def ts_interface_name(wire)
  wire.split('::').join
end

def emit_ts_layer(layer, classes)
  out = +"// @generated by rust/ceradoc-rs/codegen/generate_models.rb — do not edit.\n"
  out << "// Typed model structures for the #{layer[:id]} layer (wire key #{layer[:wire_key].inspect}).\n\n"
  classes.keys.sort.each do |wire|
    iface = ts_interface_name(wire)
    out << "export interface #{layer[:prefix]}#{iface} {\n"
    out << "  #{layer[:wire_key]}: #{wire.inspect};\n"
    classes[wire].each do |attr|
      opt = attr.collection ? '' : '?'
      out << "  #{attr.name}#{opt}: #{ts_type(attr, layer)} | null;\n"
    end
    out << "}\n\n"
  end
  out << "export type #{layer[:prefix]}ScalarOrModel = string | #{layer[:prefix]}Model;\n\n"
  out << "export type #{layer[:prefix]}Model =\n"
  out << classes.keys.sort.map { |w| "  | #{layer[:prefix]}#{ts_interface_name(w)}" }.join("\n")
  out << ";\n"
  out
end

FileUtils.mkdir_p(OUT_DIR)
FileUtils.rm_f(Dir["#{OUT_DIR}/*.rs"])

rust_mods = []
ts_all = +"// @generated by rust/ceradoc-rs/codegen/generate_models.rb — do not edit.\n"

LAYERS.each do |layer|
  classes = collect_layer(layer)
  rust_mods << layer[:id]
  File.write(File.join(OUT_DIR, "#{layer[:id]}.rs"), emit_rust_layer(layer, classes))
  ts_all << "\n" << emit_ts_layer(layer, classes)
end

File.write(File.join(OUT_DIR, 'mod.rs'), <<~RUST)
  // @generated by rust/ceradoc-rs/codegen/generate_models.rb — do not edit.
  //! Typed model structures generated from the model definitions (#390):
  //! one module per model layer, each a serde representation of the wire.

  #![allow(clippy::module_inception)]

  #{rust_mods.map { |m| "pub mod #{m};" }.join("\n")}
RUST
File.write(TS_OUT, ts_all)

total = LAYERS.sum { |l| collect_layer(l).size }
puts "generated #{LAYERS.size} layers / #{total} classes -> #{OUT_DIR}, #{TS_OUT}"
