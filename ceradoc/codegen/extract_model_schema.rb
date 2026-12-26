# frozen_string_literal: true

# Extracts the runtime-neutral model schema consumed by generate_models.rb.
# Run from the repository root:
#   ruby ceradoc/codegen/extract_model_schema.rb
#   ruby ceradoc/codegen/extract_model_schema.rb --check

require 'json'
require 'fileutils'

ROOT = File.expand_path('../..', __dir__)
SCHEMA_PATH = File.expand_path('../schema/model_schema.json', __dir__)

$LOAD_PATH.unshift File.join(ROOT, 'ceradoc/lib')
require 'ceradoc'
Ceradoc.const_get(:AsciiDoc)
Ceradoc.const_get(:Markdown)
Ceradoc.const_get(:Latex)
Ceradoc.const_get(:Selagraph)
Ceradoc.const_get(:Rst)

module CeradocCodegen
  SCALARS = {
    'Lutaml::Model::Type::String' => 'string',
    'Lutaml::Model::Type::Integer' => 'integer',
    'Lutaml::Model::Type::Boolean' => 'boolean',
    'Lutaml::Model::Type::Date' => 'string'
  }.freeze

  LAYERS = [
    {
      id: 'core',
      wire_key: 'type',
      discriminator_attr: :type,
      prefix: 'Core',
      root: 'DocumentElement',
      registry: Ceradoc::CoreModel::TYPE_TO_CLASS.transform_values { |n| Object.const_get(n) },
      poly_marker: ->(attr, _klass) { attr.polymorphic? }
    },
    {
      id: 'adoc',
      wire_key: 'model',
      discriminator_attr: :model_type,
      prefix: 'Adoc',
      root: 'Document',
      registry: Ceradoc::AsciiDoc::Model::DataSerialization::TYPE_TO_CLASS,
      poly_marker: lambda { |attr, _klass|
        attr.polymorphic? || attr.options[:polymorphic].is_a?(Array)
      },
      render_nil_marker: lambda { |attr, _klass|
        model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
        (model_typed && !attr.collection?) ||
          (!attr.collection? && attr.options.key?(:default))
      }
    },
    {
      id: 'md',
      wire_key: 'model',
      discriminator_attr: :model_type,
      prefix: 'Md',
      root: 'Document',
      registry: Ceradoc::Markdown::Serialization::TYPE_TO_CLASS.transform_values do |n|
        Object.const_get(n)
      end,
      poly_marker: lambda { |attr, _klass|
        attr.polymorphic? || attr.options[:polymorphic].is_a?(Array) ||
          attr.type == Ceradoc::Markdown::Base
      }
    },
    {
      id: 'latex',
      wire_key: 'type',
      discriminator_attr: :type,
      prefix: 'Latex',
      root: 'Document',
      registry: Ceradoc::Latex::Model::TYPE_TO_CLASS.transform_values do |n|
        Object.const_get(n)
      end,
      poly_marker: ->(attr, _klass) { attr.polymorphic? }
    },
    {
      id: 'selagraph',
      wire_key: 'model',
      discriminator_attr: :model_type,
      prefix: 'Selagraph',
      root: 'Document',
      registry: Ceradoc::Selagraph::Model::TYPE_TO_CLASS,
      poly_marker: ->(attr, _klass) { attr.polymorphic? },
      render_nil_marker: lambda { |attr, _klass|
        model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
        (model_typed && !attr.collection?) ||
          (!attr.collection? && attr.options.key?(:default))
      }
    },
    {
      id: 'rst',
      wire_key: 'type',
      discriminator_attr: :type,
      prefix: 'Rst',
      root: 'Document',
      registry: Ceradoc::Rst::Model::Base::TYPE_TO_CLASS.transform_values do |n|
        Object.const_get(n)
      end,
      poly_marker: ->(attr, _klass) { attr.polymorphic? }
    }
  ].freeze

  module_function

  def build_schema
    {
      'version' => 1,
      'layers' => LAYERS.map do |layer|
        {
          'id' => layer[:id],
          'wire_key' => layer[:wire_key],
          'discriminator_attr' => layer[:discriminator_attr].to_s,
          'prefix' => layer[:prefix],
          'root' => layer[:root],
          'classes' => collect_layer(layer),
          'default_wire' => collect_default_wire(layer)
        }
      end
    }
  end

  def collect_layer(layer)
    known_wires = layer[:registry].keys.reject { |w| w == 'Base' }
    classes = {}
    layer[:registry].keys.sort.each do |wire|
      next if wire == 'Base'

      klass = layer[:registry][wire]
      attrs = klass.attributes.keys.reject { |a| a == layer[:discriminator_attr] }
      classes[wire] = attrs.map { |a| attr_record(klass.attributes[a], layer, known_wires) }
    end
    classes
  end

  # The wire JSON of a default-constructed model: the serialization a
  # Rust/Python/TS materializer starts from before applying the fields
  # the parse produced. Extracted through the generated lutaml
  # serializer (the same machinery the parity vectors are sealed with).
  def collect_default_wire(layer)
    layer[:registry].keys.sort.each_with_object({}) do |wire, out|
      next if wire == 'Base'

      klass = layer[:registry][wire]
      out[wire] = JSON.parse(klass.new.to_json)
    rescue StandardError
      next
    end
  end

  # Whether assigning nil explicitly renders a null on the wire (the
  # `render_nil` rule option). Each lane states its own rule through
  # `render_nil_marker`, mirroring its generated `rule_options`: the adoc
  # and Selagraph lanes render nil for an unset model-typed attribute (and
  # for a scalar that declares a default), the other lanes never set it.
  def render_nil?(attr, layer)
    marker = layer[:render_nil_marker]
    return false unless marker

    marker.call(attr, nil)
  end

  def poly_scalar?(poly_list)
    poly_list.is_a?(Array) && poly_list.any? { |m| SCALARS.key?(m.name.to_s) }
  end

  def attr_record(attr, layer, known_wires)
    collection = attr.collection?
    poly_list = attr.options[:polymorphic]
    poly = layer[:poly_marker].call(attr, nil)

    render_nil = render_nil?(attr, layer)
    return record(attr, :passthrough, collection, render_nil: render_nil) if poly && poly_list.is_a?(Array) && poly_list.any?(Symbol)
    return record(attr, :poly_scalar, collection, render_nil: render_nil) if poly && poly_scalar?(poly_list)
    return record(attr, :poly, collection, render_nil: render_nil) if poly

    type = attr.type
    type_name = type.is_a?(Class) ? type.name : type.to_s
    return record(attr, :scalar, collection, render_nil: render_nil, scalar: SCALARS[type_name]) if SCALARS.key?(type_name)

    if type.is_a?(Class) && type < Lutaml::Model::Serializable
      wire = type_name.delete_prefix('Ceradoc::CoreModel::')
                      .delete_prefix('Ceradoc::AsciiDoc::Model::')
                      .delete_prefix('Ceradoc::Markdown::')
                      .delete_prefix('Ceradoc::Latex::Model::')
                      .delete_prefix('Ceradoc::Selagraph::Model::')
                      .delete_prefix('Ceradoc::Rst::Model::')
      return record(attr, :model, collection, render_nil: render_nil, model_wire: wire) if known_wires.include?(wire)
    end

    record(attr, :passthrough, collection, render_nil: render_nil)
  end

  def record(attr, kind, collection, scalar: nil, model_wire: nil, render_nil: false)
    {
      'name' => attr.name.to_s,
      'kind' => kind.to_s,
      'scalar' => scalar,
      'model_wire' => model_wire,
      'collection' => collection,
      'render_nil' => render_nil
    }
  end
end

if $PROGRAM_NAME == __FILE__
  json = "#{JSON.pretty_generate(CeradocCodegen.build_schema)}\n"
  if ARGV.include?('--check')
    current = File.exist?(SCHEMA_PATH) ? File.read(SCHEMA_PATH) : ''
    abort('model schema out of date; run extract_model_schema.rb') unless current == json

    puts 'model schema up to date'
  else
    FileUtils.mkdir_p(File.dirname(SCHEMA_PATH))
    File.write(SCHEMA_PATH, json)
    puts "wrote #{SCHEMA_PATH}"
  end
end
