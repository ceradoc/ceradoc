# frozen_string_literal: true

module Ceradoc
  # Parse / serialize / convert pipeline. Single source of truth for
  # the document transformation flow; every step reads formats, hooks
  # and policy from a {Context} (the default Context, {Ceradoc.context},
  # unless one is passed in). Public API on +Ceradoc+ delegates here.
  module Pipeline
    class << self
      # Parse text to a document model. Graph mode: +include::+
      # directives survive as +CoreModel::Include+ link nodes — no
      # file I/O happens during parse. Splicing included content is
      # a separate, explicit step (see +Ceradoc.resolve_includes+).
      def parse(text, format:, context: Ceradoc.context, **options)
        format_module = context.get_format(format)
        raise UnsupportedFormatError.new(format, available: context.registered_formats) unless format_module

        text = context.hooks.invoke(:before_parse, text, format: format)
        result = if options.empty?
                   format_module.parse_to_core(text)
                 else
                   format_module.parse_to_core(text, **options)
                 end
        context.hooks.invoke(:after_parse, result, format: format)
      end

      def resolve_includes(document, base_dir:,
                           missing_include: :error,
                           max_depth: Ceradoc::ResolveIncludes::DEFAULT_MAX_DEPTH,
                           allow_unsafe: false,
                           resolver: nil,
                           include_formats: nil,
                           source_path: nil,
                           diagnostics: nil,
                           context: Ceradoc.context)
        resolver = Ceradoc::IncludeResolver.coerce(
          resolver,
          base_dir: base_dir,
          allow_unsafe: allow_unsafe
        )
        Ceradoc::ResolveIncludes.call(
          document,
          resolver: resolver,
          base_dir: base_dir,
          missing_include: missing_include,
          max_depth: max_depth,
          include_formats: include_formats,
          source_path: source_path,
          diagnostics: diagnostics,
          context: context
        )
      end

      def rewrite_links(document, rewriter: nil, &)
        Ceradoc::LinkRewriter.rewrite(document, rewriter: rewriter, &)
      end

      # Explicit adoption pass for +embed::+ link nodes (#397): splices
      # the adopted document in with header merge + clause dedup per the
      # policy. Never runs during parse (two-step API).
      def resolve_embeds(document, base_dir:,
                         policy: CoreModel::AdoptionPolicy.new,
                         resolver: nil,
                         max_depth: Ceradoc::ResolveEmbeds::DEFAULT_MAX_DEPTH,
                         diagnostics: nil,
                         context: Ceradoc.context)
        Ceradoc::ResolveEmbeds.call(
          document,
          base_dir: base_dir,
          policy: policy,
          resolver: resolver,
          max_depth: max_depth,
          diagnostics: diagnostics,
          context: context
        )
      end

      def information_graph(document, source_format: nil, source_document: nil)
        CoreModel::InformationGraph.from_document(
          document, source_format: source_format, source_document: source_document
        )
      end

      # Explicit resolution pass for typed {CoreModel::EmbeddedContent}
      # snippet references (for example typed blocks inside table cells).
      def resolve_snippets(document, base_dir:, resolver: nil,
                           allow_unsafe: false,
                           max_depth: Ceradoc::ResolveSnippets::DEFAULT_MAX_DEPTH,
                           diagnostics: nil,
                           context: Ceradoc.context)
        Ceradoc::ResolveSnippets.call(
          document,
          base_dir: base_dir,
          resolver: resolver,
          allow_unsafe: allow_unsafe,
          max_depth: max_depth,
          diagnostics: diagnostics,
          context: context
        )
      end

      # Resolve every reference (xref, citation, link, include, image,
      # footnote) in a parsed document using a unified content-graph
      # model. Mirrors +resolve_includes+ in shape: two-step, immutable.
      #
      # Step one always runs: every Edge is resolved through the
      # Resolver and the +missing+/+ambiguous+ policies are enforced
      # (raise or warn). Step two is opt-in: with +materialize: true+
      # the tree is rebuilt with each Edge replaced by the output of
      # the Materializer registered for its
      # [kind, presentation, format] tuple.
      #
      # The input document is never mutated. With +materialize: false+
      # the input document itself is returned; with +materialize: true+
      # a new document is returned that structurally shares untouched
      # subtrees with the input (treat both as immutable). Nodes whose
      # kind has no registered materializer are preserved unchanged.
      #
      # @param document [CoreModel::Base] parsed document
      # @param catalog [Reference::Catalog::*] index of addressable Content
      # @param presentation [Reference::Presentation::Base] slicing and ordering
      # @param resolver [Reference::Resolver::Base, nil] defaults to CatalogResolver
      # @param missing [Symbol] :warn (default), :silent, :error, :passthrough
      # @param ambiguous [Symbol] :disambiguate (default), :first, :error
      # @param materialize [Boolean] when true, replace edges with rendered inlines
      # @param format [Symbol, nil] target format for materializer lookup
      #   (:html, :asciidoc, ...); nil matches format-agnostic materializers
      # @return [CoreModel::Base] the input document (validation only) or
      #   a new materialized document
      #
      # @example Resolve cross-references into HTML links
      #   doc = Ceradoc.parse(text, format: :asciidoc)
      #   catalog = Ceradoc::Reference::Catalog::Local.from_doc(doc)
      #   presentation = Ceradoc::Reference::Presentation::SingleDocument.new
      #   resolved = Ceradoc.resolve_references(
      #     doc,
      #     catalog: catalog,
      #     presentation: presentation,
      #     materialize: true,
      #     format: :html
      #   )
      def resolve_references(document, catalog:, presentation:,
                             resolver: nil,
                             missing: :warn,
                             ambiguous: :disambiguate,
                             materialize: false,
                             format: nil)
        Ceradoc::Reference::Resolution.new(
          catalog: catalog,
          presentation: presentation,
          resolver: resolver,
          missing: missing,
          ambiguous: ambiguous,
          materialize: materialize,
          format: format
        ).call(document)
      end

      def convert(text, from:, to:, context: Ceradoc.context, markup_profile: nil, **options)
        # The pinned engine's asciidoc->asciidoc fast path writes a table
        # cell's escaped delimiter (`\|`) unescaped; the CoreModel lane's
        # TableCellEscaping restores it, so route that input there.
        escaped_table_delimiter =
          %i[asciidoc adoc].include?(from.to_s.to_sym) &&
          text.to_s.include?('\\|')
        directive_markdown =
          %i[markdown md].include?(from.to_s.to_sym) &&
          text.to_s.match?(/^(?:include|embed)::/m)
        fast_path_allowed = options.empty? && markup_profile.nil? &&
                            context.hooks.list.none? && !directive_markdown &&
                            !escaped_table_delimiter
        if fast_path_allowed
          fast = Native.convert(text, from: from, to: to)
          return fast if fast
        end

        parse_options = markup_profile.nil? ? {} : { markup_profile: markup_profile }
        core = parse(text, format: from, context: context, **parse_options)
        serialize(core, to: to, context: context, **options)
      end

      def to_core(model, context: Ceradoc.context)
        return model if model.is_a?(CoreModel::Base)

        context.registry.each_value do |format_module|
          next unless format_module.handles_model?(model)

          return format_module.to_core(model)
        end

        raise TransformationError, "No transformer found for #{model.class}"
      end

      def serialize(model, to:, allow_unresolved_includes: false, context: Ceradoc.context, **)
        format_module = context.get_format(to)
        raise UnsupportedFormatError.new(to, available: context.registered_formats) unless format_module

        Ceradoc::Validation.guard_unresolved_includes!(model, format_module) unless allow_unresolved_includes

        model = context.hooks.invoke(:before_serialize, model, format: to)
        result = format_module.serialize(model, **)
        context.hooks.invoke(:after_serialize, result, format: to)
      end

      def build(&)
        CoreModel::DocumentElement.build(children: [], &)
      end

      def parse_file(path, format: nil, context: Ceradoc.context, **options)
        raise FileNotFoundError, path unless File.exist?(path)

        source_format = format || context.detect_format(path)
        raise UnsupportedFormatError, "Could not detect format for: #{path}" unless source_format

        format_module = context.get_format(source_format)
        raise UnsupportedFormatError.new(source_format, available: context.registered_formats) unless format_module

        if context.binary_format?(source_format)
          return options.empty? ? format_module.parse_to_core(path) : format_module.parse_to_core(path, **options)
        end

        content = File.read(path)
        content = context.hooks.invoke(:before_parse, content, format: source_format)
        result = if options.empty?
                   format_module.parse_file_to_core(path, content)
                 else
                   format_module.parse_file_to_core(path, content, **options)
                 end
        context.hooks.invoke(:after_parse, result, format: source_format)
      end

      def convert_file(path, to:, from: nil, context: Ceradoc.context, markup_profile: nil, **)
        source_format = from || context.detect_format(path)
        raise UnsupportedFormatError, "Could not detect format for: #{path}" unless source_format

        parse_options = markup_profile.nil? ? {} : { markup_profile: markup_profile }
        core = parse_file(path, format: source_format, context: context, **parse_options)
        serialize(core, to: to, context: context, **)
      end
    end
  end
end
