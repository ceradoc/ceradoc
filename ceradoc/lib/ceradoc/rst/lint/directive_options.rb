# frozen_string_literal: true

module Ceradoc
  module Rst
    module Lint
      # RST002 — every option a directive carries must be one that directive
      # accepts. Severity: warning (docutils reports an unknown option and
      # ignores it, so the author's intent silently does not happen).
      #
      # The option vocabulary is {DirectiveTable}; a directive it does not
      # name is skipped, never guessed at.
      class DirectiveOptions < Ceradoc::Lint::Rule
        rule_id 'RST002'
        applies_to :rst

        SEVERITY = 'warning'

        def check(document, path)
          directives(document).flat_map do |directive|
            accepted = DirectiveTable.options(directive.name)
            next [] if accepted.nil?

            unknown_options(directive, accepted).map do |option|
              build_diagnostic(path: path, severity: SEVERITY,
                               message: ".. #{directive.name}:: has no :#{option.name}: option")
            end
          end
        end

        private

        def unknown_options(directive, accepted)
          Array(directive.options).reject { |option| accepted.include?(option.name.to_s) }
        end

        def directives(document)
          Ceradoc::Lint::Walker.nodes(document).grep(Ceradoc::Rst::Model::Directive)
        end
      end
    end
  end
end
