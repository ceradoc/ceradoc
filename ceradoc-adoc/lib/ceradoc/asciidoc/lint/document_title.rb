# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Lint
      # ADOC002 — a document should have exactly one title: the
      # level-0 `=` heading carried by the document header.
      class DocumentTitle < Ceradoc::Lint::Rule
        rule_id 'ADOC002'
        applies_to :asciidoc

        # Title content is a TextElement (or a raw string on legacy
        # paths); the flag checks the spelled text either way.
        def title_text(title)
          case content = title.content
          when String then content
          when Array then content.map { |part| part.is_a?(String) ? part : part.content.to_s }.join
          else content.to_s
          end
        end

        def check(document, path)
          title = document.header&.title
          text = case title
                 when Ceradoc::AsciiDoc::Model::Title then title_text(title)
                 when String then title
                 end
          return [] if text && !text.strip.empty?

          [build_diagnostic(path: path,
                            message: 'document has no level-0 title (= ...)')]
        end
      end
    end
  end
end
