## [Unreleased]

### Added

- Selagraph is a model-authoring language with an interpretive mode. A
  preamble directive states the mode — `mode: markup` is the default, so every
  existing document stays valid and inert, with `{`, `(` and the tilde sigils
  as literal text — and `mode: interpretive` makes the document a program
  (#630).
- An interpretive document authors its own vocabulary:
  `module <name> { type … extends … { requires: …, allows: […], title: … }
  meta … { field: primitive }  fn …(params) -> result }`. A declared module is
  imported with the existing `use`, its types qualify as `<module>.<type>`, and
  a declared type is the schema a typed section is checked against, so adding
  semantics is writing a document rather than editing a schema file (#630).
- In interpretive mode `{ … }` is an expression over a node | list | scalar
  result algebra — path steps, the axes `this`, `parent`, `root`, `doc`,
  `types` and `modules`, predicates, comparisons and comprehensions — evaluated
  against an explicit immutable context stack (document → module → section →
  block → annotation) with lexical name resolution. An unresolved path yields a
  diagnostic instead of disappearing (#630).
- A document can inspect its own model (`types.available`, `modules.loaded`,
  `this.path`, `this.type`, `model.describe(<type>)`), derive content with
  `rule` blocks whose product is spliced as if authored, and state executable
  conformance with `assert <expression>`. A rule's `depth: <n>` slot bounds its
  own recursion (#630).
- `Ceradoc::Selagraph.evaluate(document_or_text, modules:, options:)` runs an
  interpretive document as a pure function of `(document, modules, options)`:
  the input model is never mutated and the result carries the derived document,
  the diagnostics and the assertion outcomes. Evaluation works in any Ractor
  (#630).

### Fixed

- A Selagraph document opened with `= Title` no longer loses its body: the
  blocks the parser nests under the title are lifted to the document body, so a
  titled document reaches CoreModel — and every other format — intact (#626).
- A LaTeX list nested inside a list item converts instead of raising
  `NoMethodError`: the nested environment becomes a `ListBlock` in the canonical
  `nested_list` slot, and the item's own flat text is derived from its blocks
  (#626).
- LaTeX inline runs no longer reach Markdown and HTML as empty delimiters:
  `\textbf`, `\emph`, `\textit`, `\texttt`, `\underline`, `\sout` and `\href`
  carry their text in `content`, which is what those lanes render, so
  `\textbf{x}` is `**x**` and not `****`. The reverse direction reads the flat
  text of a lane that declares no children, so `*x*` written to LaTeX comes back
  as `\textbf{x}` and not `\textbf{}`. Selagraph styled runs carry their text
  the same way (#626).
- HTML `<strong>`/`<em>` carry their text in the canonical inline `content`
  field as well as `nested_elements`, so HTML → Markdown yields `**text**`
  instead of `****` and HTML → HTML keeps the text. The engine's
  `md_from_core` reads `content` and falls back to the structured subtree.
- Native Markdown parsing keeps nested lists nested (2-space and 4-space
  indentation, arbitrary depth) through the format model and CoreModel.
- AsciiDoc and Markdown parse and serialize the typed inline citation node via
  the `cite:[keys,locator=?,prefix=?,suffix=?]` macro; the pinned-engine
  `EngineDegradation` shims that degraded a citation to a cross-reference are
  deleted from both lanes.

### Changed

- Refreshed the feature support matrix: the four runtimes, the parse lane each
  format runs on, per-feature columns for LaTeX, reStructuredText and
  Selagraph, and the limits of each format.
- Converted the tables in the feature matrix and the format reference pages to
  AsciiDoc table syntax; they were written in Markdown table syntax, which
  AsciiDoc renders as plain text.

## [3.0.26] - 2026-12-25

### Added

- Typed inline citation node in CoreModel
  (`Ceradoc::CoreModel::CitationElement`). A LaTeX `\cite` round-trips as
  `\cite` instead of becoming a cross-reference; AsciiDoc and Markdown cannot
  express a citation yet, so those lanes degrade one to the cross-reference
  they can write (#615, #619).
- The native materializer is format-agnostic: each format declares a
  `NATIVE_LAYER_REGISTRATION` beside its `FORMAT_REGISTRATION`, so adding a
  layer is a declaration rather than an edit to the materializer (#610, #618).

### Changed

- Removed the Metanorma model bridge, which now lives in the metanorma gem,
  together with its optional integration bundle, its CI lane and the release
  step that refreshed that bundle's lockfile (#606).
- Cleared 31 RuboCop todo entries for RSpec and Lint style (#604, #620).

## [3.0.25] - 2026-12-25

### Added

- LaTeX is typed and structural: a 210-line PARG grammar owns the preamble/body
  split, sectioning, environments, math, lists, floats and the tabular grid,
  and the model is one typed class per construct (37 of them). The parser is a
  capture-tree builder and shrank from 552 to 237 lines (#613).
- Selagraph is a first-class format: a 308-line PARG grammar, a typed model,
  and the two CoreModel transformers every format costs (#614).
- reStructuredText is a structural PARG grammar with a typed model — sections,
  transitions, directives, field lists, lists, block quotes, line blocks,
  doctest blocks, and grid and simple tables (#616).

### Changed

- Replaced the remaining hand-rolled model serialization with the mappings
  lutaml-model generates, and wrapped the bare strings that reached two
  Markdown model collections (#612).

## [3.0.24] - 2026-12-25

### Added

- Deep Ractor conformance: text, HTML, ODT, DOCX, OSCAL, and Mirror operations
  run in non-main Ractors; per-Ractor registries and frozen global tables.
- DOCX compatibility shim for the remaining rubyzip/Uniword dynamic-method and
  class-state gaps, so DOCX parse and model serialization work in workers.

### Changed

- Release hygiene refresh (#605).

## [3.0.23] - 2026-12-24

- Native-language markup normalization for CJK input (`markup_profile: :cjk`) (#81).

## [3.0.22] - 2026-12-24

- Completed CHAM support, the mixed-format information graph, snippet
  resolution, the LaTeX parser, and the ODT parser (#577, #576, #125, #86, #136).
- Published linux-gnu platform gems and refreshed the metanorma lock.

## [3.0.21] - 2026-12-24

- Fixed information-graph stats on header elements and Mirror definition-list
  inline markup (#592, #593).

## [3.0.20] - 2026-12-23

- Added the CoreModel needs/provides interface and structured xref arguments (#590).
- Added generic block objects for AsciiDoc and Markdown (#587, #588, #589).

## [3.0.19] - 2026-12-23

- Added CHAM and LaTeX parsing models, mixed-format graphs, and snippet resolution.
- Added the OSCAL catalog output format (#18).
- Mapped DOCX symbol-font PUA glyphs to Unicode (#514).
- Added precompiled platform gems and the native Rust parse/serialize lanes.

## [3.0.18] - 2026-12-17

- Consolidated the format gems into the single `ceradoc` gem.
- Migrated Ruby parsing and transforms to the native engine.

## [3.0.2]–[3.0.17] - 2026-11-26 – 2026-12-15

- Maintenance releases: dependency and engine pins, CI/platform fixes, and
  documentation refreshes.

## [3.0.1] - 2026-11-24

- Project renamed: Coradoc is now **Coridoc** (Cor, Latin: heart + I, interoperable + Doc, document).
  Repository moved to [github.com/coridoc/coridoc](https://github.com/coridoc/coridoc); website at
  [www.ceradoc.org](https://www.ceradoc.org).
- Gems republished under the new names — `coridoc` 3.0.0/3.0.1, `coridoc-adoc` 2.0.36/2.0.37,
  `coridoc-markdown` 1.0.15/1.0.16, `coridoc-html` 1.1.23/1.1.24, `coridoc-docx` 0.1.6/0.1.7,
  `coridoc-mirror` 0.1.11/0.1.12. Legacy `coradoc*` gems are frozen.
- Ruby namespace `Coradoc` -> `Coridoc`; CLI `coridoc`; environment variables `CORIDOC_*`.


## [0.3.0] - 2024-05-21

- Merge reverse_adoc into coradoc

## [0.1.0] - 2023-01-08

- Initial release
