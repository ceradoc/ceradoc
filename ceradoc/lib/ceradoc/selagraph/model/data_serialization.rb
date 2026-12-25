# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # Format-model data serialization (the #384 walker pattern applied to
      # the Selagraph model layer): every Base subclass gets a generated
      # key_value mapping carrying the `model` discriminator, and attributes
      # whose type is a model class dispatch through the shared class map on
      # both lanes, so a polymorphic collection round-trips as its concrete
      # members instead of loading back as the declared base class (#1292).
      module DataSerialization
        PREFIX = 'Ceradoc::Selagraph::Model::'

        class << self
          # Walk the Model namespace, declare the mappings, freeze the
          # registry. Must run after every autoload above is registered
          # because the walker const_gets each model constant.
          def walk!
            walk_model_tree(Model, [])
            TYPE_TO_CLASS.freeze
          end

          private

          def walk_model_tree(namespace, visited)
            namespace.constants.each do |name|
              k = namespace.const_get(name)
              next if visited.include?(k)

              visited << k
              if k.is_a?(Class) && k < Base
                register_model(k)
                walk_model_tree(k, visited)
              elsif k.is_a?(Module)
                walk_model_tree(k, visited)
              end
            end
          end

          def register_model(klass)
            full_name = klass.name
            return if full_name.nil?

            TYPE_TO_CLASS[full_name.delete_prefix(PREFIX)] = klass
            declare_key_value_mapping(klass)
          end

          def rule_options(attr)
            options = {}
            model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
            if model_typed && !attr.collection?
              options[:render_nil] = true
            else
              options[:render_empty] = true
              options[:render_nil] = true if !attr.collection? && attr.options.key?(:default)
            end
            options[:polymorphic] = Model::POLYMORPHIC if attr.polymorphic? || attr.options[:polymorphic]
            options[:render_default] = true unless model_typed && !attr.collection?
            options
          end

          def declare_key_value_mapping(klass)
            attrs = klass.attributes.except(:model_type)
            rules = attrs.transform_values { |attr| rule_options(attr) }
            klass.key_value do
              map 'model', to: :model_type, render_default: true
              rules.each do |name, options|
                map name.to_s, to: name, **options
              end
            end
          end
        end
      end
    end
  end
end
