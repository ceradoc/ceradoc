# frozen_string_literal: true

module Ceradoc
  # Format registry, detection, and capability introspection. Single
  # source of truth for "what formats exist and what can they do?",
  # extracted from the top-level Ceradoc façade. Public API on
  # +Ceradoc+ delegates here.
  module FormatCatalog
    class << self
      def registry
        @registry ||= Registry.new
      end

      def register_format(format_name, format_module, **options)
        format_module.extend(FormatModule::Interface) unless format_module.is_a?(FormatModule::Interface)
        registry.register(format_name, format_module, options)
        FormatModule.validate!(format_module, format_name)
      end

      def get_format(format_name)
        registry.get(format_name) || lazy_load_format(format_name)
      end

      # Load a format module lazily on first lookup when the user only
      # required "ceradoc" (autoload targets in ceradoc.rb).
      FORMAT_LOADERS = {
        asciidoc: %i[AsciiDoc],
        markdown: %i[Markdown],
        cham: %i[Cham],
        latex: %i[Latex],
        html: %i[Html],
        htm: %i[Html],
        docx: %i[Docx],
        oscal: %i[Oscal],
        mirror_json: %i[Mirror MirrorJsonFormat],
        mirror_yaml: %i[Mirror MirrorYamlFormat]
      }.freeze

      def lazy_load_format(format_name)
        return nil if format_name.nil? || format_name.to_s.empty?

        loader = FORMAT_LOADERS[format_name.to_sym]
        return nil unless loader

        begin
          loader.reduce(Ceradoc) { |mod, const| mod.const_get(const) }
        rescue NameError, LoadError
          return nil
        end

        registry.get(format_name)
      end

      def registered_formats
        registry.list
      end

      def detect_format(filename)
        best = detect_registered_format(filename)
        return best if best

        FORMAT_LOADERS.each_key { |format_name| lazy_load_format(format_name) }
        detect_registered_format(filename)
      end

      def detect_registered_format(filename)
        downcase_name = filename.to_s.downcase
        best = nil
        best_length = -1
        registry.each_key do |name|
          opts = registry.options_for(name)
          extensions = opts[:extensions] || []
          extensions.each do |ext|
            suffix = ext.to_s.downcase
            next unless downcase_name.end_with?(suffix)
            next unless suffix.length > best_length

            best = name
            best_length = suffix.length
          end
        end
        best
      end

      def binary_format?(format)
        opts = registry.options_for(format)
        opts&.fetch(:binary, false) == true
      end

      def normalize_format(name)
        return nil unless name

        key = name.to_s.downcase
        registry.each_key do |fmt_name|
          opts = registry.options_for(fmt_name)
          return fmt_name if opts[:aliases]&.include?(key)
        end
        key.to_sym
      end

      def serialize_format?(format)
        mod = get_format(format)
        return false unless mod

        mod.serialize?
      end

      def parse_format?(format)
        mod = get_format(format)
        return false unless mod

        mod.public_methods.include?(:parse_to_core) || mod.public_methods.include?(:parse)
      end

      def capabilities
        registered_formats.each_with_object({}) do |name, caps|
          caps[name] = {
            parse: parse_format?(name),
            serialize: serialize_format?(name)
          }
        end
      end

      def resolve_output_format(output_file, default: :html)
        return default unless output_file

        detect_format(output_file) || default
      end
    end
  end
end
