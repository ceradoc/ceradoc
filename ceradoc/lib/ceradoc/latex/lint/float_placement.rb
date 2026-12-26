# frozen_string_literal: true

module Ceradoc
  module Latex
    module Lint
      # LATEX003 — float placement: a float may not contain another float.
      # Severity: error (LaTeX refuses to typeset a float inside a float
      # ("Not in outer par mode"), so the document does not build).
      #
      # Only the nesting is checked because only the nesting is modelled: a
      # float's optional placement argument (`\begin{figure}[htbp]`) is not
      # captured by the LaTeX grammar yet, so a rule about `[h]` versus `[t]`
      # would have nothing to read — recorded in
      # docs/_references/limitations.adoc.
      class FloatPlacement < Ceradoc::Lint::Rule
        rule_id 'LATEX003'
        applies_to :latex

        SEVERITY = 'error'

        FLOATS = [
          Ceradoc::Latex::Model::Figure
        ].freeze

        def check(document, path)
          floats(document).flat_map { |float| nested(float, path) }
        end

        private

        def floats(document)
          Ceradoc::Lint::Walker.nodes(document).select { |node| float?(node) }
        end

        def nested(float, path)
          Ceradoc::Lint::Walker.nodes(float).drop(1).select { |node| float?(node) }.map do |inner|
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "#{name_of(inner)} is nested inside #{name_of(float)}: " \
                                      'a float may not contain a float')
          end
        end

        def float?(node)
          FLOATS.any? { |klass| node.is_a?(klass) }
        end

        def name_of(node)
          node.class.name.split('::').last.downcase
        end
      end
    end
  end
end
