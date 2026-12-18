# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Format-model data serialization (the #384 walker pattern applied
      # to the AsciiDoc model layer): every Base subclass gets a
      # generated key_value mapping carrying the `model` discriminator
      # (Base#model_type), and attributes declared with an attribute
      # level polymorphic list dispatch through the shared class map on
      # both lanes. Without it the default generated mappings emit no
      # discriminator and a polymorphic collection cannot round-trip —
      # its members load back as the declared base class (#1292 loader
      # lane).
      module DataSerialization
        PREFIX = 'Ceradoc::AsciiDoc::Model::'
        TYPE_TO_CLASS = {} # rubocop:disable Style/MutableConstant -- populated by the walker, frozen after
        POLYMORPHIC = { attribute: 'model', class_map: TYPE_TO_CLASS }.freeze

        class << self
          # True once the walk finished; the Declared block strategy's
          # load-time registration consults it to know whether the
          # registry it iterates is complete.
          attr_accessor :serializer_registration_pending

          def walk!
            walk_model_tree(Model, [])
            TYPE_TO_CLASS.freeze
            # The serializer side may have loaded mid-walk (AdocWrap
            # declarations force it from the Inline layer) and its
            # load-time registration then saw a partial registry. The
            # walk's end is the only guaranteed-complete point: resolve
            # the pending registration only when one was left behind —
            # a data-lane-only consumer that never touched serializers
            # pays nothing.
            return unless serializer_registration_pending

            Serializer::Serializers::Block::Declared.register_declaring_models!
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
            # A single model-typed attribute (AttributeList et al.) puts
            # nil ON the wire as an explicit null: omitting it lets the
            # declaration's default manufacture an empty model where the
            # source had none. Collections of models keep their empty
            # array on the wire — the initialize_empty contract (#384).
            model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
            if model_typed && !attr.collection?
              options[:render_nil] = true
            else
              options[:render_empty] = true
              options[:render_nil] = true if !attr.collection? && attr.options.key?(:default)
            end
            options[:polymorphic] = POLYMORPHIC if attr.polymorphic? || attr.options[:polymorphic]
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
