# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Lint
      # SEL003 — every `{ path }` interpolation must resolve against the
      # document's vocabulary. Severity: error (an unresolved interpolation
      # evaluates to nothing, so the text simply disappears from the output).
      #
      # A path is read as the expression layer reads it: an optional `this.`
      # qualifier, the module that owns the vocabulary, then either
      # `meta.<group>[.<field>]` or a declared type name. A module the
      # document only `use`s is opaque, so its paths are not reported.
      class Interpolations < Ceradoc::Lint::Rule
        rule_id 'SEL003'
        applies_to :selagraph

        SEVERITY = 'error'

        THIS = 'this'
        META = 'meta'
        IMPLICIT_MODULES = %w[document].freeze

        def check(document, path)
          vocabulary = vocabulary_of(document)
          imported = imports_of(document)
          groups = meta_groups(document)

          interpolations(document).filter_map do |node|
            reason = unresolved(node, vocabulary, imported, groups)
            next if reason.nil?

            build_diagnostic(path: path, severity: SEVERITY, message: reason)
          end
        end

        private

        # Why the interpolation does not resolve, or nil when it does.
        def unresolved(node, vocabulary, imported, groups)
          segments = node.segments.reject { |segment| segment == THIS }
          source = node.path.to_s
          # A bare `{ name }` is a lexical binding of an interpretive
          # document's context, which the linter cannot see — not a path.
          return nil if segments.length < 2

          module_name = segments[0]
          return nil if IMPLICIT_MODULES.include?(module_name)
          return nil if imported.include?(module_name) && !vocabulary.module?(module_name)
          return "{ #{source} } names no module of this document" unless vocabulary.module?(module_name)

          resolve_rest(segments.drop(1), module_name, vocabulary, groups, source)
        end

        def resolve_rest(rest, module_name, vocabulary, groups, source)
          if rest.first == META
            meta_reason(rest.drop(1), module_name, groups, source)
          else
            type_reason(rest, module_name, vocabulary, source)
          end
        end

        def meta_reason(rest, module_name, groups, source)
          group = rest[0]
          fields = groups[[module_name, group].join('.')]
          return "{ #{source} } names no meta group #{module_name}.#{group}" if fields.nil?
          return nil if rest.length < 2
          return nil if fields.include?(rest[1])

          "{ #{source} } names no field #{rest[1]} of meta group #{module_name}.#{group}"
        end

        def type_reason(rest, module_name, vocabulary, source)
          qualified = [module_name, rest.join('.')].join('.')
          return nil if vocabulary.type?(qualified)

          "{ #{source} } names no type #{qualified} of module #{module_name}"
        end

        # `module.group` -> the group's declared field names.
        def meta_groups(document)
          nodes(document).grep(Ceradoc::Selagraph::Model::ModuleDeclaration)
                         .each_with_object({}) do |declaration, out|
            Array(declaration.metas).each do |meta|
              names = Array(meta.fields).map { |field| field.name.to_s }
              out[[declaration.name, meta.name].join('.')] = names
            end
          end
        end

        def interpolations(document)
          nodes(document).grep(Ceradoc::Selagraph::Model::Interpolation)
        end

        def vocabulary_of(document)
          Ceradoc::Selagraph::Vocabulary.build(
            nodes(document).grep(Ceradoc::Selagraph::Model::ModuleDeclaration)
          )
        end

        def imports_of(document)
          nodes(document).grep(Ceradoc::Selagraph::Model::ModuleImport)
                         .map { |import| import.name.to_s }
        end

        def nodes(document)
          Ceradoc::Lint::Walker.nodes(document)
        end
      end
    end
  end
end
