# frozen_string_literal: true

require 'json'

module Ceradoc
  module Native
    # Materializes the native engine's wire JSON back into Ruby model
    # objects through the generated lutaml-model classes (#543).
    #
    # `from_json` is the lutaml loader lane, but loading a partial wire
    # document re-applies omitted attribute defaults on the next
    # serialization (e.g. a Document without a header gains the default
    # empty Header). The native parse lane's wire shape is the parse's
    # explicit shape, so the materializer constructs each model from the
    # attributes the wire actually carries (`klass.new(**present)`),
    # preserving both the values and the lxml serialization shape.
    #
    # The class roots and discriminators come from the shared model
    # schema layers:
    #   adoc -> Ceradoc::AsciiDoc::Model, wire key "model"
    #   md   -> Ceradoc::Markdown,        wire key "model"
    #   core -> Ceradoc::CoreModel,       wire key "type"
    module Materializer
      ROOTS = {
        'adoc' => ['Ceradoc::AsciiDoc::Model', 'model'].freeze,
        'md' => ['Ceradoc::Markdown', 'model'].freeze,
        'core' => ['Ceradoc::CoreModel', 'type'].freeze
      }.freeze

      # Reference edge option subclasses live under Ceradoc::Reference::Edge
      # (core wire `type` discriminator) rather than Ceradoc::CoreModel.
      REFERENCE_TYPES = {
        'NavigationOptions' => 'Ceradoc::Reference::Edge::NavigationOptions',
        'CitationOptions' => 'Ceradoc::Reference::Edge::CitationOptions',
        'LinkOptions' => 'Ceradoc::Reference::Edge::LinkOptions',
        'IncludeOptions' => 'Ceradoc::Reference::Edge::IncludeOptions',
        'ImageRefOptions' => 'Ceradoc::Reference::Edge::ImageRefOptions',
        'FootnoteRefOptions' => 'Ceradoc::Reference::Edge::FootnoteRefOptions',
        'FrontmatterValue' => 'Ceradoc::CoreModel::FrontmatterBlock::FrontmatterValue',
        'FrontmatterEntry' => 'Ceradoc::CoreModel::FrontmatterBlock::FrontmatterEntry'
      }.freeze

      module_function

      # Parse wire JSON text and materialize the model tree for +layer+.
      def from_json(layer, text)
        build(layer, JSON.parse(text))
      end

      # Recursively materialize a wire value: arrays map, discriminator
      # maps become model instances, scalars pass through.
      def build(layer, value)
        root, discriminator = ROOTS.fetch(layer.to_s) do
          raise ArgumentError, "unknown materializer layer #{layer.inspect}"
        end
        case value
        when Array
          value.map { |item| build(layer, item) }
        when Hash
          type = value[discriminator]
          return value.transform_values { |item| build(layer, item) } unless type.is_a?(String)

          attrs = {}
          value.each do |attribute, item|
            next if attribute == discriminator

            attrs[attribute.to_sym] = build(layer, item)
          end
          resolve_for(root, type, value).new(**attrs)
        else
          value
        end
      end

      def resolve_for(root, type, value)
        # The wire name "IncludeOptions" is shared: the CoreModel include
        # options carry the selector fields directly, while the Reference
        # edge wrapper nests them under `include_options`.
        if root == 'Ceradoc::CoreModel' && type == 'IncludeOptions' &&
           value.is_a?(Hash) && !value.key?('include_options')
          return resolve('Ceradoc::CoreModel', '__CoreIncludeOptions')
        end

        resolve(root, type)
      end

      def resolve(root, type)
        path = if type == '__CoreIncludeOptions'
                 'Ceradoc::CoreModel::IncludeOptions'
               else
                 REFERENCE_TYPES.fetch(type) { "#{root}::#{type}" }
               end
        @classes ||= {}
        @classes[path] ||= Object.const_get(path)
      end
    end
  end
end
