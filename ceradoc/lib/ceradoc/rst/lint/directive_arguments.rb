# frozen_string_literal: true

module Ceradoc
  module Rst
    module Lint
      # RST001 — a directive's argument must be present when the directive
      # requires one and absent when it takes none. Severity: warning
      # (docutils reports the directive and drops it, so the block is lost
      # from the output but the rest of the document builds).
      #
      # The vocabulary is {DirectiveTable} — a directive it does not name is
      # skipped, never guessed at.
      class DirectiveArguments < Ceradoc::Lint::Rule
        rule_id 'RST001'
        applies_to :rst

        SEVERITY = 'warning'

        def check(document, path)
          directives(document).filter_map do |directive|
            usage = DirectiveTable.argument_usage(directive.name)
            next if usage.nil?

            diagnostic_for(directive, usage, path)
          end
        end

        private

        def diagnostic_for(directive, usage, path)
          name = directive.name.to_s
          case usage
          when :required
            return nil unless blank?(directive.argument)

            build_diagnostic(path: path, severity: SEVERITY,
                             message: ".. #{name}:: requires an argument")
          when :none
            return nil if blank?(directive.argument)

            build_diagnostic(path: path, severity: SEVERITY,
                             message: ".. #{name}:: takes no argument (found " \
                                      "#{directive.argument.to_s.inspect})")
          end
        end

        def blank?(value)
          value.to_s.strip.empty?
        end

        def directives(document)
          Ceradoc::Lint::Walker.nodes(document).grep(Ceradoc::Rst::Model::Directive)
        end
      end
    end
  end
end
