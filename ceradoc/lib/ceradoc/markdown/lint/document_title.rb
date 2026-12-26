# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Lint
      # MD025 — a document carries one level-1 heading (markdownlint MD025,
      # front-matter title aside). Severity: warning (the document renders,
      # but a second top-level heading makes the outline ambiguous).
      #
      # Headings are top-level blocks in the Markdown model, so the check is
      # a count over them — no text is scanned.
      class DocumentTitle < Ceradoc::Lint::Rule
        rule_id 'MD025'
        applies_to :markdown

        SEVERITY = 'warning'
        TOP_LEVEL = 1

        def check(document, path)
          titles = Array(document.blocks).grep(Ceradoc::Markdown::Heading)
                                         .select { |heading| heading.level == TOP_LEVEL }
          return [] if titles.length < 2

          titles.drop(1).map do |heading|
            build_diagnostic(path: path, severity: SEVERITY,
                             message: "multiple top-level headings: #{heading.text.inspect}")
          end
        end
      end
    end
  end
end
