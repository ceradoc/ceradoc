# frozen_string_literal: true

module Ceradoc
  module Rst
    module Lint
      # RST004 — substitution definitions and their uses must agree.
      # Severity: warning (an unresolved `|name|` typesets as literal text
      # with the bars, so the document builds and reads wrong).
      #
      #   * a `|name|` reference with no `.. |name|` definition;
      #   * a `.. |name|` definition defining the same name twice.
      #
      # Both halves read the model: {SubstitutionDefinition} and
      # {SubstitutionReference} are typed nodes, so no text is scanned.
      class Substitutions < Ceradoc::Lint::Rule
        rule_id 'RST004'
        applies_to :rst

        SEVERITY = 'warning'

        def check(document, path)
          nodes = Ceradoc::Lint::Walker.nodes(document)
          definitions = nodes.grep(Ceradoc::Rst::Model::SubstitutionDefinition)
          references = nodes.grep(Ceradoc::Rst::Model::SubstitutionReference)

          undefined(references, definitions, path) + duplicates(definitions, path)
        end

        private

        def undefined(references, definitions, path)
          names = definitions.map { |definition| definition.name.to_s }
          references.reject { |reference| names.include?(reference.name.to_s) }.map do |reference|
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "|#{reference.name}| has no .. |#{reference.name}| definition")
          end
        end

        # The FIRST definition is the one docutils uses; name the offender
        # once per duplicated name so an author sees one diagnostic per
        # mistake.
        def duplicates(definitions, path)
          counts = Hash.new(0)
          definitions.each { |definition| counts[definition.name.to_s] += 1 }
          reported = []

          definitions.filter_map do |definition|
            name = definition.name.to_s
            next unless counts[name] > 1
            next if reported.include?(name)

            reported << name
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "|#{name}| is defined #{counts[name]} times")
          end
        end
      end
    end
  end
end
