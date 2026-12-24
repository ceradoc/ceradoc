## [Unreleased]

### Added

- Deep Ractor conformance: text, HTML, ODT, DOCX, OSCAL, and Mirror operations
  run in non-main Ractors; per-Ractor registries and frozen global tables.
- DOCX compatibility shim for the remaining rubyzip/Uniword dynamic-method and
  class-state gaps, so DOCX parse and model serialization work in workers.

### Changed

- Release workflow refreshes `gemfiles/metanorma.gemfile.lock` in the version
  bump PR, keeping the optional metanorma bundle aligned with each release.
- Refreshed the feature support matrix for CHAM, LaTeX, ODT, OSCAL, Mirror,
  native-language markup, DOCX serialization, and supported Ruby versions.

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
