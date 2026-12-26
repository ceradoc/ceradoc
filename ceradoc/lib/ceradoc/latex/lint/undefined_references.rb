# frozen_string_literal: true

module Ceradoc
  module Latex
    module Lint
      # LATEX001 — every `\ref` / `\eqref` / `\autoref` must target a
      # `\label` the document declares. Severity: warning (an unresolved
      # reference typesets as "??", so the document is wrong but still
      # builds).
      #
      # Labels live on the model as typed attributes (`Section#label`,
      # `Figure#label`, `Image#label`, `ListItem#label`), so the check reads
      # the tree; it never scans for `\label` in prose.
      class UndefinedReferences < Ceradoc::Lint::Rule
        rule_id 'LATEX001'
        applies_to :latex

        SEVERITY = 'warning'

        def check(document, path)
          labels = declared_labels(document)

          references(document).filter_map do |reference|
            target = reference.target.to_s.strip
            next if target.empty? || labels.include?(target)

            build_diagnostic(path: path, severity: SEVERITY,
                             message: "\\ref{#{target}} has no \\label in this document")
          end
        end

        private

        # Every value of a typed `label` attribute in the tree.
        def declared_labels(document)
          nodes(document).filter_map do |node|
            node.label if node.class.attributes.key?(:label)
          end
        end

        def references(document)
          nodes(document).grep(Ceradoc::Latex::Model::CrossReference)
        end

        def nodes(document)
          Ceradoc::Lint::Walker.nodes(document)
        end
      end
    end
  end
end
