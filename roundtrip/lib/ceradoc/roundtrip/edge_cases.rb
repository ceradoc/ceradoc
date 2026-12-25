# frozen_string_literal: true

module Ceradoc
  module Roundtrip
    # Generated edge-case corpus: small constructs that fixture files rarely
    # isolate. Each entry is [name, source text].
    module EdgeCases
      ASCIIDOC = {
        'empty' => '',
        'blank-lines-only' => "\n\n\n",
        'title-only' => "= Title\n",
        'paragraph-no-trailing-newline' => 'Just text',
        'unicode' => "= Ünïcødé\n\nSnowman ☃ and 日本語 and emoji 🙂.\n",
        'nested-sections' => "= T\n\n== A\n\n=== B\n\n==== C\n\ntext\n",
        'nested-unordered' => "* a\n** b\n*** c\n* d\n",
        'nested-ordered' => ". a\n.. b\n... c\n. d\n",
        'definition-list' => "term:: definition\nother:: more\n",
        'listing-block' => "[source,ruby]\n----\nputs 1\n----\n",
        'admonition' => "NOTE: be careful\n",
        'table' => "|===\n|a |b\n\n|1 |2\n|===\n",
        'inline-markup' => "Some *bold*, _italic_, `mono`, and ^sup^ ~sub~.\n",
        'link-and-xref' => "https://example.com[Example] and <<anchor,text>>.\n",
        'attribute-entry' => ":author: Someone\n\ntext {author}\n"
      }.freeze

      MARKDOWN = {
        'empty' => '',
        'blank-lines-only' => "\n\n\n",
        'paragraph-no-trailing-newline' => 'Just text',
        'unicode' => "# Ünïcødé\n\nSnowman ☃ and 日本語 and emoji 🙂.\n",
        'atx-levels' => "# 1\n\n## 2\n\n### 3\n\n###### 6\n",
        'setext' => "Title\n=====\n\nSub\n---\n",
        'nested-unordered' => "- a\n    - b\n        - c\n- d\n",
        'ordered-start' => "3. three\n4. four\n",
        'fenced-code' => "```ruby\nputs 1\n```\n",
        'blockquote' => "> quoted\n> more\n",
        'emphasis-markers' => "*a* _b_ **c** __d__ `e`\n",
        'link-and-image' => "[t](https://example.com \"title\") ![alt](x.png)\n",
        'table' => "| a | b |\n|---|---|\n| 1 | 2 |\n",
        'hard-break' => "line one  \nline two\n",
        'horizontal-rule' => "a\n\n---\n\nb\n",
        'frontmatter' => "---\ntitle: T\n---\n\n# H\n"
      }.freeze

      # A LaTeX edge case is a complete document. The serializer always
      # writes `\documentclass` + `\begin{document}`, so a bare fragment
      # gains document metadata on re-parse and its model is not a fixed
      # point — the two fragment entries below are kept precisely to pin
      # that (see roundtrip/vectors/expected_downgrades.yml).
      def self.latex_document(body)
        "\\documentclass{article}\n\\begin{document}\n\n#{body}\\end{document}\n"
      end

      LATEX = {
        'empty' => '',
        'blank-lines-only' => "\n\n\n",
        'paragraph-no-trailing-newline' => latex_document('Just text'),
        'unicode' => latex_document("\\section{Ünïcødé}\n\nSnowman ☃ and 日本語 and emoji 🙂.\n"),
        'nested-sections' => latex_document("\\section{A}\n\\subsection{B}\n\\subsubsection{C}\n\\paragraph{D}\n\ntext\n"),
        'nested-unordered' => latex_document("\\begin{itemize}\n\\item a\n\\begin{itemize}\n\\item b\n\\end{itemize}\n\\item c\n\\end{itemize}\n"),
        'nested-ordered' => latex_document("\\begin{enumerate}\n\\item a\n\\begin{enumerate}\n\\item b\n\\end{enumerate}\n\\item c\n\\end{enumerate}\n"),
        'listing-block' => latex_document("\\begin{verbatim}\nputs 1\n\\end{verbatim}\n"),
        'table' => latex_document("\\begin{tabular}{ll}\na & b \\\\\n1 & 2 \\\\\n\\end{tabular}\n"),
        'inline-markup' => latex_document("Some \\textbf{bold}, \\emph{italic}, \\texttt{mono}, \\underline{under}.\n"),
        'link-and-xref' => latex_document("See \\ref{sec:one} and \\cite[p.~3]{key}.\n"),
        'display-math' => latex_document("Text.\n\\[x^2 = 1\\]\n"),
        'figure-with-caption' => latex_document("\\begin{figure}\n\\includegraphics{a.png}\n\\caption{Cap}\n\\end{figure}\n"),
        'footnote' => latex_document("Text.\\footnote{Note.}\n"),
        'quote-block' => latex_document("\\begin{quote}\nQuoted.\n\\end{quote}\n"),
        # `\textsc` is documented to survive only as plain text
        # (docs/_references/feature-matrix.adoc, LaTeX limitations 6).
        'smallcaps' => latex_document("Text \\textsc{small caps} here.\n")
      }.freeze

      RST = {
        'empty' => '',
        'blank-lines-only' => "\n\n\n",
        'paragraph-no-trailing-newline' => 'Just text',
        'unicode' => "Ünïcødé\n=========\n\nSnowman ☃ and 日本語 and emoji 🙂.\n",
        'nested-sections' => "T\n=\n\nA\n-\n\nB\n~\n\nC\n^\n\ntext\n",
        'nested-unordered' => "* a\n\n  * b\n\n* c\n",
        'nested-ordered' => "1. a\n\n   1. b\n\n2. c\n",
        'definition-list' => "T\n=\n\nterm\n  definition\n",
        'literal-block' => "T\n=\n\nText::\n\n  literal\n",
        'blockquote' => "T\n=\n\n  quoted\n",
        'line-block' => "T\n=\n\n| one\n| two\n",
        'doctest-block' => "T\n=\n\n>>> print(1)\n1\n",
        'directive' => "T\n=\n\n.. note:: Careful\n   :class: warn\n\n   Body.\n",
        'grid-table' => "T\n=\n\n+---+---+\n| a | b |\n+===+===+\n| c | d |\n+---+---+\n",
        'grid-table-span' => "T\n=\n\n+---+---+\n| a | b |\n+---+---+\n| 1 + 2 |\n+---+---+\n",
        # a simple table is CoreModel::Table too, so it comes back as a
        # grid table (docs/_references/feature-matrix.adoc, RST
        # limitations 2) — pinned as an expected downgrade
        'simple-table' => "T\n=\n\n===  ===\na    b\n===  ===\n",
        'inline-markup' => "T\n=\n\nSome *emphasis*, **strong**, ``literal``.\n",
        'roles' => "T\n=\n\n:emphasis:`words` and :literal:`code`.\n",
        'link-and-xref' => "T\n=\n\n`Example <https://example.com>`_ and `phrase`_.\n",
        'anonymous-reference' => "T\n=\n\n`text`__\n\n__ https://example.com\n",
        'footnote-and-citation' => "T\n=\n\n.. [1] Note.\n.. [CIT] Cite.\n\nSee [1]_ and [CIT]_.\n",
        'substitution' => "T\n=\n\n.. |sub| replace:: text\n\nUses |sub|.\n",
        # a NON-docinfo field list is a CoreModel::DefinitionList and comes
        # back as one (docs/_references/feature-matrix.adoc, RST
        # limitations 3) — pinned as an expected downgrade
        'field-list' => "T\n=\n\ntext\n\n:field one: value one\n",
        'internal-target' => "T\n=\n\n.. _anchor:\n\nText.\n",
        'image-directive' => "T\n=\n\n.. image:: a.png\n   :width: 200px\n",
        'figure-directive' => "T\n=\n\n.. figure:: a.png\n\n   A caption.\n",
        'transition' => "T\n=\n\na\n\n----\n\nb\n",
        'inline-escapes' => "T\n=\n\nNot emphasis: \\*stars\\* stay literal.\n"
      }.freeze

      SELAGRAPH = {
        'empty' => '',
        'blank-lines-only' => "\n\n\n",
        'paragraph-no-trailing-newline' => 'Just text',
        'unicode' => "= Ünïcødé\n\nSnowman ☃ and 日本語 and emoji 🙂.\n",
        'nested-sections' => "= T\n\n~~ A\n\n~~~ B\n\n~~~~ C\n\ntext\n",
        'nested-unordered' => "* a\n** b\n* c\n",
        'nested-ordered' => "1. a\n\n   1. b\n\n2. c\n",
        # `.` is an ordered-list marker in the grammar
        'ordered-list-dot' => "= T\n\n. a\n. b\n",
        'listing-block' => "[source]\n----\nputs 1\n----\n",
        'quote-block' => "= T\n\n[quote]\n____\nQuoted.\n____\n",
        'admonition' => "= T\n\n[NOTE]\n====\nBe careful.\n====\n",
        'table' => "= T\n\n|===\n| a | b\n| c | d\n|===\n",
        'inline-markup' => "= T\n\nSome *bold*, _italic_, `mono`.\n",
        'link-and-xref' => "= T\n\nhttps://example.com[Example] and <<anchor>>.\n",
        'xref-spellings' => "= T\n\n<<target>> and <<target,text>>.\n",
        'hard-break' => "= T\n\none +\ntwo\n",
        'metadata-block' => "meta {\n  language: en\n}\n",
        'module-import' => "use iso-standard\n",
        'typed-section' => "~~ Scope\n  type: iso-standard.section.scope\n\nThis document specifies.\n",
        'footnote' => "= T\n\nText.footnote:[A note.]\n"
      }.freeze

      module_function

      # @return [Array<Case>]
      def all
        { asciidoc: ASCIIDOC, markdown: MARKDOWN, latex: LATEX, rst: RST,
          selagraph: SELAGRAPH }.flat_map do |format, table|
          table.map { |name, text| Case.new("#{format}:edge/#{name}", format, text, 'edge case') }
        end
      end
    end
  end
end
