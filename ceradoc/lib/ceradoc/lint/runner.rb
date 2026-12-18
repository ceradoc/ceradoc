# frozen_string_literal: true

require 'tmpdir'

module Ceradoc
  module Lint
    # Runs rules over the format model trees a SourceGraph exposes.
    # Files parse lazily — only when a rule set exists for their
    # format — so linting a mixed corpus costs nothing for formats
    # without rules.
    class Runner
      def initialize(format: nil, only: nil, except: nil,
                     registry: Ceradoc::Lint.registry)
        @format = format
        @only = only
        @except = except
        @registry = registry
      end

      attr_reader :registry

      # Rules for a format, lazily loading the format's lint ruleset on
      # first sight — mirrors FormatCatalog.lazy_load_format.
      LINT_LOADERS = {
        asciidoc: %i[AsciiDoc Lint],
        adoc: %i[AsciiDoc Lint],
        markdown: %i[Markdown Lint],
        md: %i[Markdown Lint]
      }.freeze

      # @param sources [String, Array<String>, SourceGraph::Graph]
      # @return [Array<Diagnostic>]
      def run(sources)
        graph = build_graph(sources)
        graph.nodes.flat_map { |node| lint_node(node) }
             .sort_by { |v| [v.anchor, v.code] }
      end

      private

      def build_graph(sources)
        return sources if sources.is_a?(SourceGraph::Graph)

        SourceGraph.build(Array(sources), sidecar: null_sidecar)
      end

      # Lint runs should never silently create cache entries in the
      # user's XDG dir unless persist is explicit.
      def null_sidecar
        SourceGraph::Sidecar.new(File.join(Dir.tmpdir, "ceradoc-lint-#{Process.pid}"))
      end

      def lint_node(node)
        format = @format || node.format
        rules = rules_for(format)
        return [] if rules.empty?

        rules.flat_map { |rule| rule.new.check(node.parsed, node.path) }
      rescue Ceradoc::UnsupportedFormatError
        []
      end

      def rules_for(format)
        rules = @registry.for_format(format, only: @only, except: @except)
        return rules unless rules.empty? && !format.nil?

        return rules unless load_lint_for(format)

        @registry.for_format(format, only: @only, except: @except)
      end

      def load_lint_for(format)
        if %i[html htm].include?(format.to_sym)
          require 'ceradoc/html'
          Ceradoc.const_get(:Html).const_get(:Lint)
        else
          loader = LINT_LOADERS[format.to_sym]
          return false unless loader

          loader.reduce(Ceradoc) { |mod, const| mod.const_get(const) }
        end
        true
      rescue NameError, LoadError
        false
      end
    end
  end
end
