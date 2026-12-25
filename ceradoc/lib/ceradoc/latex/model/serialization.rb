# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      module Serialization; end

      # Polymorphic data-serialization registry for the LaTeX model —
      # the same contract CoreModel and ceradoc-mirror use.
      #
      # 1. `TYPE_TO_CLASS` — demodulized class name → full class name. The
      #    discriminator value on the wire is the demodulized name, which is
      #    also the default of every model's `type` attribute.
      # 2. `POLYMORPHIC` — the lutaml polymorphic config shared by every
      #    heterogeneous-collection mapping (`inlines`, `blocks`,
      #    `children`): it reads the wire `type` and resolves the class.
      # 3. Generated `key_value` (json/yaml/hash) mappings for every model
      #    class, so the whole tree serializes and rebuilds through the
      #    framework — no hand-rolled to_h/from_h anywhere.
      #
      # The table and the mappings are populated by the walker at the bottom
      # of this file, after every class constant is registered for autoload
      # in ../model.rb. Adding a LaTeX model class = defining it (any file,
      # autoloaded) — the walker picks it up with no edits here (OCP).
      TYPE_TO_CLASS = {} # rubocop:disable Style/MutableConstant -- populated by the walker, frozen after
      POLYMORPHIC = { attribute: 'type', class_map: TYPE_TO_CLASS }.freeze

      # Wire name of the class discriminator.
      TYPE_WIRE_KEY = 'type'

      class << self
        private

        # Register every `Model::Base` subclass under `namespace` and
        # declare its generated key_value mappings.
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

          TYPE_TO_CLASS[demodulized_name(klass)] = full_name
          # The mapping block is instance_eval'd by lutaml, so the rule
          # table is computed here and closed over there.
          rules = klass.attributes.except(:type).transform_values { |attr| rule_options(attr) }
          klass.key_value do
            map TYPE_WIRE_KEY, to: :type, render_default: true
            rules.each do |name, options|
              map name.to_s, to: name, **options
            end
          end
        end

        # Collections marked `polymorphic_class: true` at declaration
        # dispatch through POLYMORPHIC; everything else uses its declared
        # element type as-is. `render_empty` keeps a parsed "" or [] on the
        # wire so a round-trip does not turn a set value into nil, and
        # `render_default` keeps declared defaults (`type`, `[]`, `1`) on
        # the wire — except for an unset model-typed attribute, which must
        # stay absent rather than materialize as an empty object.
        def rule_options(attr)
          options = { render_empty: true }
          model_typed = attr.type.is_a?(Class) && attr.type < Lutaml::Model::Serializable
          options[:render_default] = true unless model_typed && !attr.collection?
          options[:polymorphic] = POLYMORPHIC if attr.polymorphic?
          options
        end
      end
    end
  end
end

module Ceradoc
  module Latex
    module Model
      # Populate the registry and generate the mappings now that every class
      # constant is registered for autoload in ../model.rb. `const_get`
      # triggers each autoload, so the walk is complete regardless of the
      # order the classes were first referenced in.
      walk_model_tree(Model, [])
      TYPE_TO_CLASS.freeze
    end
  end
end
