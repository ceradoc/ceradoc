# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Serialization support for AsciiDoc models.
      #
      # This module registers the `asciidoc` format with Lutaml::Model,
      # enabling the `asciidoc do ... end` DSL in model classes.
      #
      # IMPORTANT: This module must be loaded BEFORE any model class
      # that uses the `asciidoc` DSL. It is loaded eagerly by model.rb
      # to ensure the format is registered early.
      #
      module Serialization
        autoload :Errors, "#{__dir__}/serialization/errors"
        autoload :AsciidocAdapter, "#{__dir__}/serialization/asciidoc_adapter"
        autoload :AsciidocMappingRule, "#{__dir__}/serialization/asciidoc_mapping_rule"
        autoload :AsciidocMapping, "#{__dir__}/serialization/asciidoc_mapping"
        autoload :AsciidocTransform, "#{__dir__}/serialization/asciidoc_transform"

        # Register the asciidoc format with Lutaml::Model
        # This enables the `asciidoc do ... end` DSL in model classes
        def self.register_format!
          Lutaml::Model::FormatRegistry.register(
            :asciidoc,
            mapping_class: AsciidocMapping,
            adapter_class: AsciidocAdapter,
            transformer: AsciidocTransform
          )
        end

        # Register format when this module is loaded
        register_format!
      end
    end
  end
end
