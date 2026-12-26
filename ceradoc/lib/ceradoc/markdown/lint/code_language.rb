# frozen_string_literal: true

module Ceradoc
  module Markdown
    module Lint
      # MD040 — a fenced code block names its language (markdownlint MD040).
      # Severity: warning (the block renders unhighlighted, and a reader or a
      # converter cannot tell prose from code).
      #
      # `language` is a typed attribute of {Ceradoc::Markdown::CodeBlock}, so
      # the check reads the model.
      class CodeLanguage < Ceradoc::Lint::Rule
        rule_id 'MD040'
        applies_to :markdown

        SEVERITY = 'warning'

        def check(document, path)
          blocks(document).filter_map do |block|
            next unless block.language.to_s.strip.empty?

            build_diagnostic(path: path, severity: SEVERITY,
                             message: 'fenced code block has no language')
          end
        end

        private

        def blocks(document)
          Ceradoc::Lint::Walker.nodes(document).grep(Ceradoc::Markdown::CodeBlock)
        end
      end
    end
  end
end
