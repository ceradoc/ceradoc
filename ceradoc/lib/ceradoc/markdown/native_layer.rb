# frozen_string_literal: true

module Ceradoc
  module Markdown
    # The Markdown native materialization layer: the wire fixups this
    # format needs around the generated lutaml loader.
    #
    # Declared to Ceradoc::Native::LayerCatalog through
    # NATIVE_LAYER_REGISTRATION (see markdown.rb), so the shared
    # {Ceradoc::Native::Materializer} never names a format.
    module NativeLayer
      TEXT_MODEL = 'Text'
      # Collections the from_core wire fills with bare text runs.
      TEXT_COLLECTIONS = %w[children blocks].freeze
      private_constant :TEXT_MODEL, :TEXT_COLLECTIONS

      module_function

      # The Markdown from_core wire carries bare text runs in `children`
      # and `blocks` collections; wrap them as Text model records before
      # lutaml loads.
      def normalize(value)
        case value
        when Array
          value.map { |item| normalize(item) }
        when Hash
          value.each_with_object({}) { |(key, item), out| out[key] = normalize_entry(key, item) }
        else
          value
        end
      end

      # ---- wire fixups ----

      def normalize_entry(key, value)
        return normalize(value) unless TEXT_COLLECTIONS.include?(key) && value.is_a?(Array)

        value.map { |child| child.is_a?(String) ? text_record(child) : normalize(child) }
      end

      def text_record(text)
        { 'model' => TEXT_MODEL, 'attributes' => [], 'content' => text }
      end
    end
  end
end
