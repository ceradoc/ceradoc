# frozen_string_literal: true

module Ceradoc
  module Latex
    module Lint
      # LATEX002 — a `\cite` key must be defined by a `\bibitem` in the
      # document. Severity: warning (LaTeX typesets an undefined citation as
      # "[?]", so the document is wrong but still builds).
      #
      # Only a document that carries its own `thebibliography` environment is
      # checked: that environment is the one whose keys the MODEL knows (it is
      # carried verbatim as a {RawEnvironment}). A document that reads its
      # entries from an external `.bib` (`\bibliography{…}`) keeps its keys
      # outside the file, so the rule stays silent rather than guessing —
      # recorded in docs/_references/limitations.adoc.
      class CitationKeys < Ceradoc::Lint::Rule
        rule_id 'LATEX002'
        applies_to :latex

        SEVERITY = 'warning'

        BIBLIOGRAPHY = 'thebibliography'
        BIBITEM_PREFIX = '\\bibitem'

        def check(document, path)
          keys = bibliography_keys(document)
          return [] if keys.empty?

          citations(document).flat_map do |citation|
            missing = citation_keys(citation).reject { |key| keys.include?(key) }
            missing.map do |key|
              build_diagnostic(path: path, severity: SEVERITY,
                               message: "\\cite{#{key}} is not in the bibliography")
            end
          end
        end

        private

        # A comma-separated `\cite{a,b}` target, trimmed.
        def citation_keys(citation)
          citation.target.to_s.split(',').map(&:strip).reject(&:empty?)
        end

        def citations(document)
          nodes(document).grep(Ceradoc::Latex::Model::Citation)
        end

        # The `\bibitem{key}` declarations of every `thebibliography`
        # environment in the tree. The environment is modelled verbatim, so
        # its body is the model's own record of the keys.
        def bibliography_keys(document)
          nodes(document).select { |node| bibliography?(node) }
                         .flat_map { |environment| bibitem_keys(environment.content.to_s) }
        end

        def bibliography?(node)
          node.is_a?(Ceradoc::Latex::Model::RawEnvironment) && node.name.to_s == BIBLIOGRAPHY
        end

        def bibitem_keys(content)
          content.each_line.filter_map do |line|
            stripped = line.strip
            next unless stripped.start_with?(BIBITEM_PREFIX)

            key_after_optional(stripped.delete_prefix(BIBITEM_PREFIX))
          end
        end

        # `{key}` after `\bibitem`, optionally preceded by a `[label]`
        # argument.
        def key_after_optional(rest)
          rest = rest.strip
          rest = rest[(rest.index(']') + 1)..] if rest.start_with?('[') && rest.include?(']')
          return nil unless rest.start_with?('{')

          rest[1..].to_s.split('}', 2).first&.strip
        end

        def nodes(document)
          Ceradoc::Lint::Walker.nodes(document)
        end
      end
    end
  end
end
