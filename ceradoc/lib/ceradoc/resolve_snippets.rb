# frozen_string_literal: true

module Ceradoc
  # Explicit resolution pass for {CoreModel::EmbeddedContent} snippet nodes.
  #
  # Parsing leaves embedded snippets as typed references; this pass parses
  # each source through the registered format parser into CoreModel and
  # splices the resulting typed children at the reference position. It is
  # non-destructive: the input document is not mutated and resolution returns
  # a new tree. The pass is format-agnostic and resolves cross-format targets
  # through FormatCatalog (AsciiDoc, Markdown, CHAM, ...).
  class ResolveSnippets
    DEFAULT_MAX_DEPTH = 16

    attr_reader :diagnostics

    def self.call(core, base_dir:, resolver: nil, allow_unsafe: false,
                  max_depth: DEFAULT_MAX_DEPTH, diagnostics: nil,
                  context: Ceradoc.context)
      resolver = IncludeResolver.coerce(resolver, base_dir: base_dir,
                                                  allow_unsafe: allow_unsafe)
      new(resolver: resolver, base_dir: base_dir, max_depth: max_depth,
          diagnostics: diagnostics, context: context).call(core)
    end

    def initialize(resolver:, base_dir:, max_depth:, diagnostics:,
                   context: Ceradoc.context)
      @resolver = resolver
      @base_dir = base_dir
      @max_depth = max_depth
      @diagnostics = diagnostics
      @context = context
    end

    def call(core)
      expand_value(core, base_dir: File.expand_path(@base_dir), depth: 0)
    end

    private

    # Expand a node or an array of nodes. EmbeddedContent resolution returns
    # one or more replacement nodes, which are flattened at the parent slot.
    def expand_value(value, base_dir:, depth:)
      return value unless value.is_a?(CoreModel::Base) || value.is_a?(Array)
      return value.flat_map { |item| expand_value(item, base_dir: base_dir, depth: depth) } unless value.is_a?(CoreModel::Base)

      return expand_embedded(value, base_dir: base_dir, depth: depth) if value.is_a?(CoreModel::EmbeddedContent)

      expand_node(value, base_dir: base_dir, depth: depth)
    end

    def expand_node(node, base_dir:, depth:)
      changed = false
      duplicate = nil

      node.class.attributes.each_key do |name|
        next if %i[type id metadata_entries].include?(name)

        original = node.public_send(name)
        expanded = case original
                   when Array
                     if original.any?(CoreModel::Base)
                       expand_value(original, base_dir: base_dir, depth: depth)
                     else
                       original
                     end
                   when CoreModel::Base
                     expand_value(original, base_dir: base_dir, depth: depth)
                   else
                     original
                   end

        next if same_value?(expanded, original)

        duplicate ||= node.dup
        setter = "#{name}="
        expanded = expanded.first if expanded.is_a?(Array) && original.is_a?(CoreModel::Base)
        duplicate.public_send(setter, expanded)
        changed = true
      end

      changed ? duplicate : node
    end

    def same_value?(left, right)
      return left.equal?(right) if left.is_a?(CoreModel::Base) || right.is_a?(CoreModel::Base)
      return true if left.is_a?(Array) && right.is_a?(Array) &&
                     left.length == right.length &&
                     left.each_with_index.all? { |item, i| same_value?(item, right[i]) }

      left == right
    end

    def expand_embedded(node, base_dir:, depth:)
      if depth >= @max_depth
        error = Ceradoc::IncludeDepthExceededError.new(
          target: node.source.to_s, depth: depth, max: @max_depth
        )
        return report_or_raise(node, error.message, error)
      end

      target = node.source.to_s
      target_path = File.expand_path(target, base_dir)
      text = @resolver.call(target: target, base_dir: base_dir,
                            options: node.options, context: { depth: depth })
      text = apply_selectors(text.to_s, node.options)
      format = detected_parse_format(node, target_path)
      parsed = Ceradoc::Pipeline.parse(text, format: format)
      parsed = Ceradoc::IncludeSelectors::LevelOffset.call(parsed, options: node.options)
      next_base = File.dirname(target_path)

      Array(parsed.children).flat_map do |child|
        expand_value(child, base_dir: next_base, depth: depth + 1)
      end
    rescue Ceradoc::IncludeNotFoundError, Ceradoc::UnsupportedFormatError,
           Ceradoc::ParseError, Ceradoc::Cham::ParseError,
           Ceradoc::Latex::ParseError => e
      report_or_raise(node, e.message, e)
    end

    def apply_selectors(text, options)
      text = if options.lines?
               Ceradoc::IncludeSelectors::Lines.call(text, options: options)
             else
               Ceradoc::IncludeSelectors::Tags.call(text, options: options)
             end
      Ceradoc::IncludeSelectors::Indent.call(text, options: options)
    end

    def detected_parse_format(node, target_path)
      format = node.format.to_s
      unless format.empty?
        normalized = @context.normalize_format(format)
        return normalized if normalized && @context.get_format(normalized)
      end

      detected = @context.detect_format(target_path)
      return detected if detected && @context.parse_format?(detected) &&
                         !@context.binary_format?(detected)

      :asciidoc
    end

    def report_or_raise(node, message, error = nil)
      if @diagnostics
        @diagnostics << Ceradoc::Lint::Diagnostic.new(
          code: 'INC011', anchor: node.source.to_s, severity: 'warning',
          message: "snippet resolution failed: #{message}"
        )
        return [node]
      end

      raise(error || Ceradoc::IncludeNotFoundError.new(node.source.to_s))
    end
  end
end
