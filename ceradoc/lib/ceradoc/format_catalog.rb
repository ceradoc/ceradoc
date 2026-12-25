# frozen_string_literal: true

module Ceradoc
  # The static catalog of built-in formats: which module implements each
  # format and how to load it. This table is read-only and shared by
  # every Ractor. Operating state — which formats are registered, with
  # what options — lives in a {Context}; nothing here is mutated at load
  # time. Format modules declare their registration data in a frozen
  # FORMAT_REGISTRATION constant.
  module FormatCatalog
    # Built-in format name → autoload chain under Ceradoc.
    FORMAT_LOADERS = {
      asciidoc: %i[AsciiDoc].freeze,
      markdown: %i[Markdown].freeze,
      cham: %i[Cham].freeze,
      selagraph: %i[Selagraph].freeze,
      latex: %i[Latex].freeze,
      rst: %i[Rst].freeze,
      odt: %i[Odt].freeze,
      html: %i[Html].freeze,
      htm: %i[Html].freeze,
      docx: %i[Docx].freeze,
      oscal: %i[Oscal].freeze,
      mirror_json: %i[Mirror MirrorJsonFormat].freeze,
      mirror_yaml: %i[Mirror MirrorYamlFormat].freeze
    }.freeze

    class << self
      # Load every built-in format into +context+.
      def load_builtin_formats(context)
        FORMAT_LOADERS.each_key { |format_name| load_format(format_name, context) }
        context
      end

      # Load a built-in format module and register it into +context+
      # from its FORMAT_REGISTRATION declaration.
      #
      # @return [Module, nil] the format module, nil when +format_name+
      #   is not built in or its module cannot load
      def load_format(format_name, context)
        return nil if format_name.nil? || format_name.to_s.empty?

        loader = FORMAT_LOADERS[format_name.to_sym]
        return nil unless loader

        format_module = loader.reduce(Ceradoc) { |mod, const| mod.const_get(const) }
        registration = format_module.const_get(:FORMAT_REGISTRATION)
        context.register_format(registration[:name], format_module, **registration.except(:name))
        format_module
      rescue NameError, LoadError
        nil
      end
    end
  end
end
