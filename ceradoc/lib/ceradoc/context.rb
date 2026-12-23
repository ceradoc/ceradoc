# frozen_string_literal: true

module Ceradoc
  # The complete operating environment for document conversion.
  #
  # A Context owns every piece of mutable state Ceradoc works with — the
  # format registry, hooks, configuration, lint rules and the validation
  # schema — so it is self-contained: a Context created inside any
  # Ractor (or held by one tenant of a multi-tenant process) works
  # without reading or writing process-global state. Read-only content
  # (the built-in format table, model classes, sealed grammar artifacts)
  # is shared by every Context.
  #
  # The module-level API (+Ceradoc.parse+, +Ceradoc.convert+, ...) runs
  # on a default Context that is created per Ractor ({Ceradoc.context}).
  # Hold your own Context when you need isolated formats, hooks or
  # configuration:
  #
  #   context = Ceradoc::Context.new
  #   context.register_format(:myformat, MyFormat, extensions: ['.mine'])
  #   context.hooks.register(:before_parse) { |text, **| text }
  #   context.parse(source, format: :myformat)
  #
  # Built-in formats are registered from each format module's frozen
  # FORMAT_REGISTRATION declaration, never by a load-time side effect.
  class Context
    attr_reader :registry, :hooks
    # @return [Configurable::Configuration] this Context's configuration
    attr_accessor :config

    # @param config [Configurable::Configuration, nil] defaults to a fresh configuration
    def initialize(config: nil)
      @config = config || Configurable::Configuration.new
      @registry = Registry.new
      @hooks = Hooks::Registry.new
      @lint = nil
      @validation_schema = nil
      FormatCatalog.load_builtin_formats(self)
    end

    # ---- Formats ----

    def register_format(format_name, format_module, **options)
      format_module.extend(FormatModule::Interface) unless format_module.is_a?(FormatModule::Interface)
      registry.register(format_name, format_module, options)
      seed_lint_rules(format_module, into: @lint) if @lint
      FormatModule.validate!(format_module, format_name)
    end

    def registered_formats
      registry.list
    end

    def get_format(format_name)
      registry.get(format_name) || FormatCatalog.load_format(format_name, self)
    end

    # Longest-extension match over the registered formats, so
    # "x.cham.md" detects as :cham before :markdown.
    def detect_format(filename)
      downcase_name = filename.to_s.downcase
      best = nil
      best_length = -1
      registry.each_key do |name|
        (registry.options_for(name) || {})[:extensions]&.each do |ext|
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
      registry.options_for(format)&.fetch(:binary, false) == true
    end

    def normalize_format(name)
      return nil unless name

      key = name.to_s.downcase
      registry.each_key do |format_name|
        aliases = registry.options_for(format_name)[:aliases]
        return format_name if aliases&.include?(key)
      end
      key.to_sym
    end

    def serialize_format?(format)
      format_module = get_format(format)
      return false unless format_module

      format_module.serialize?
    end

    def parse_format?(format)
      format_module = get_format(format)
      return false unless format_module

      format_module.public_methods.include?(:parse_to_core) || format_module.public_methods.include?(:parse)
    end

    def capabilities
      registered_formats.each_with_object({}) do |name, caps|
        caps[name] = { parse: parse_format?(name), serialize: serialize_format?(name) }
      end
    end

    def resolve_output_format(output_file, default: :html)
      return default unless output_file

      detect_format(output_file) || default
    end

    # ---- Lint ----

    # Every format's declared rules (Lint::RULES) plus the core INC
    # family, built on first use so formats registered before then are
    # included.
    def lint
      @lint ||= Lint::Registry.new.tap do |rules|
        Lint::IncludeRules::RULES.each { |rule| rules.register(rule) }
        registry.each_value { |format_module| seed_lint_rules(format_module, into: rules) }
      end
    end

    # ---- Validation ----

    def validation_schema
      @validation_schema ||= Validation::Schema.define do
        optional :id, type: String
        optional :title, type: String
      end
    end

    attr_writer :validation_schema

    # ---- Pipeline on this Context ----

    def parse(text, format:) = Pipeline.parse(text, format: format, context: self)

    def convert(text, from:, to:, **) = Pipeline.convert(text, from: from, to: to, context: self, **)

    def serialize(model, to:, **) = Pipeline.serialize(model, to: to, context: self, **)

    def to_core(model) = Pipeline.to_core(model, context: self)

    def parse_file(path, **) = Pipeline.parse_file(path, context: self, **)

    def convert_file(path, to:, **) = Pipeline.convert_file(path, to: to, context: self, **)

    def resolve_includes(document, **) = Pipeline.resolve_includes(document, context: self, **)

    def resolve_embeds(document, **) = Pipeline.resolve_embeds(document, context: self, **)

    def resolve_snippets(document, **) = Pipeline.resolve_snippets(document, context: self, **)

    private

    def seed_lint_rules(format_module, into: lint)
      return unless format_module.const_defined?(:Lint, false)

      lint_module = format_module.const_get(:Lint)
      return unless lint_module.const_defined?(:RULES, false)

      Array(lint_module.const_get(:RULES)).each { |rule| into.register(rule) }
    end
  end
end
