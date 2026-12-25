# frozen_string_literal: true

module Ceradoc
  module Roundtrip
    class Vector
      # Adversarial vector corpus: small constructs that stress inline
      # and block machinery harder than the fixture files do. Every
      # entry passes the round-trip harness (they pin parity, not known
      # bugs) and was verified against Checker before being added.
      module Adversarial
        ASCIIDOC = {
          # inline: escaped markup must stay literal
          'inline-escapes' => "Not bold: \\*text\\* and \\_underline\\_ stay literal.\n",
          # block: header-ordered attributes + block title + delimited content
          'block-title-attrs' => ".Block title\n[source,ruby]\n----\nputs 1\n----\n",
          # block: definition list with an attached admonition block
          'dlist-attached-admonition' => "term:: def\n+[NOTE]\n====\nnote\n====\n",
          # block: table with a colspan marker mid-row
          'table-colspan' => "|===\n|a 2+|b\n|c |d\n|===\n",
          # inline: unicode punctuation inside constrained markup
          'unicode-punct' => "*Émphasis* with ☃ and 「quotes」 — em—dash\n",
          # block: delimited block nested inside a delimited block
          'nested-content-blocks' => "====\n[source]\n----\ncode\n----\n====\n"
        }.freeze

        MARKDOWN = {
          # inline: escaped emphasis markers must stay literal
          'inline-escapes' => "Not emphasis: \\*stars\\* and \\_under\\_ stay literal.\n",
          # block: loose list (blank lines between items) with nesting
          'list-loose-nesting' => "- a\n\n  - b\n\n- c\n",
          # inline: links and images with titles plus an autolink
          'link-image-titles' => "[a](b \"c\") ![d](e \"f\") <https://auto.link>\n",
          # block: alignment-row table
          'table-alignment' => "| l | c | r |\n|---|:-:|--:|\n| a | b | c |\n",
          # inline: backslash hard break between lines
          'hard-break-backslash' => "one\\\ntwo\n",
          # block: blockquote containing a nested list
          'blockquote-nested' => "> quoted *bold*\n>\n> - list in quote\n"
        }.freeze

        # A LaTeX adversarial vector is a complete document, like the
        # LaTeX edge cases (see EdgeCases.latex_document).
        LATEX = {
          # block: ordered list nested inside an unordered item
          'nested-enumerate-in-itemize' => EdgeCases.latex_document("\\begin{itemize}\n\\item a\n\\begin{enumerate}\n\\item b\n\\end{enumerate}\n\\end{itemize}\n"),
          # inline: math inside inline markup
          'inline-math-in-markup' => EdgeCases.latex_document("Text \\textbf{with $x^2$ math} here.\n"),
          # block: verbatim whose body contains markup characters
          'verbatim-with-braces' => EdgeCases.latex_document("\\begin{verbatim}\n{ a } \\command\n\\end{verbatim}\n"),
          # block: float with caption and label
          'figure-float-caption' => EdgeCases.latex_document("\\begin{figure}\n\\includegraphics{a.png}\n\\caption{Cap}\n\\label{fig:a}\n\\end{figure}\n"),
          # inline: a footnote mid-paragraph
          'footnote-in-paragraph' => EdgeCases.latex_document("Text.\\footnote{Note.} More.\n"),
          # inline: escaped braces stay literal
          'escaped-braces' => EdgeCases.latex_document("A \\{literal\\} brace.\n")
        }.freeze

        RST = {
          # block: directive with two options and a content body
          'directive-options' => "T\n=\n\n.. note:: Careful\n   :class: warn\n   :name: a\n\n   Body.\n",
          # block: grid table with a header row
          'grid-table-header' => "T\n=\n\n+---+---+\n| a | b |\n+===+===+\n| c | d |\n+---+---+\n",
          # block: blockquote containing a nested list
          'nested-blockquote' => "T\n=\n\n  outer\n\n    - inner list\n",
          # inline: a role and an embedded-URI reference in one paragraph
          'roles-and-refs' => "T\n=\n\n:emphasis:`words` and `Example <https://example.com>`_.\n",
          # inline: a substitution referenced twice in one paragraph
          'substitution-in-text' => "T\n=\n\n.. |sub| replace:: text\n\nUses |sub| twice: |sub|.\n",
          # inline: emphasis nested inside strong
          'nested-inline' => "T\n=\n\n**bold with *nested emphasis* inside**.\n"
        }.freeze

        SELAGRAPH = {
          # block: typed section carrying a field line
          'typed-section-with-field' => "~~ Scope\n  type: iso-standard.section.scope\n  obligation: normative\n\nText.\n",
          # block: metadata block with two entries
          'metadata-nested' => "meta {\n  language: en\n  script: latn\n}\n",
          # inline: xref with link text
          'xref-with-text' => "= T\n\nSee <<target,the target section>>.\n",
          # block: admonition with a block title
          'admonition-with-title' => "= T\n\n[NOTE]\n====\n.Be careful\nText.\n====\n",
          # block: listing with a language attribute
          'listing-with-language' => "[source,ruby]\n----\nputs 1\n----\n",
          # inline: a footnote and an xref in one paragraph
          'footnote-in-xref' => "= T\n\nText.footnote:[Note] and <<target>>.\n"
        }.freeze

        module_function

        # @return [Array<Case>]
        def all
          { asciidoc: ASCIIDOC, markdown: MARKDOWN, latex: LATEX, rst: RST,
            selagraph: SELAGRAPH }.flat_map do |format, table|
            table.map do |name, text|
              Case.new("#{format}:adversarial/#{name}", format, text, 'adversarial vector corpus')
            end
          end
        end
      end
    end
  end
end
