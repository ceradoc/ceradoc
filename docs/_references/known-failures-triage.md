# Known-failure triage notes

Residual entries in `roundtrip/known_failures.yml` are engine-independent
source-fixture or policy cases rather than Rust-parser or transform parity
defects.

## asciidoc-metanorma-2018

`ceradoc/spec/fixtures/metanorma_org_posts/2018-12-05-intro-to-metanorma.adoc`
places a style attribute list before the block title (`.The author ...`) and
a second attribute list before the `image::` directive. That is outside valid
AsciiDoc block metadata ordering; canonical serialization attaches the title
to the image, so the first parse contains a stray title paragraph. The fixture
is a malformed source document, not an engine transform difference.

## asciidoc-metanorma-2019

`ceradoc/spec/fixtures/metanorma_org_posts/2019-10-08-metanorma-with-latex-support-alpha.adoc`
uses the same nonstandard block-title/attribute-list ordering.

## asciidoc-syntax

`docs/_references/asciidoc-syntax.adoc` contains malformed nested listing
fence sequences (`----` delimiters nested inside a four-dash block, with stray
closing delimiters). The serializer canonicalizes the stray delimiters as a
paragraph on re-parse; the source is not valid nested-listing AsciiDoc.

## asciidoc-html-conversion

`docs/_tutorials/html-conversion.adoc` contains the same malformed nested
listing-fence pattern in tutorial code samples.

## asciidoc-markdown-serialization-spec

Resolved in #585: `docs/_references/markdown-serialization-spec.adoc`
contains AsciiDoc `[bibliography]` sections with bibliography-anchor list
lines (`* [[[commonmark,1]]] ...`); the grammar now parses those into
`Bibliography` / `BibliographyEntry` models and the document round-trips.

## markdown-mixed-list-tabs

`ceradoc-markdown/spec/fixtures/kramdown/block/08_list/mixed.text` uses
kramdown tab-after-list-marker syntax (`*\titem`). The sealed Markdown vector
contract contains vectors that intentionally parse standalone tab markers as
paragraph text; changing the grammar would invalidate those sealed vectors.
This is a fixture-level kramdown dialect conflict.

## markdown-comment-extension

`ceradoc-markdown/spec/fixtures/kramdown/block/12_extension/comment.text`
exercises kramdown comment extension blocks. Markdown serialization defaults to
`suppress_comments: true` (pinned by the generated-model serializer specs), so
CommentBlock nodes are intentionally suppressed during serialization; the
roundtrip harness expects them preserved. This is a serializer-policy case.

## markdown-footnote-backlink-inline

`ceradoc-markdown/spec/fixtures/kramdown/span/04_footnote/backlink_inline.text`
uses kramdown empty-footnote-definition folding with indented continuations.
The fold is context-dependent in kramdown and outside the CommonMark footnote
contract.

## markdown-footnote-definitions

`ceradoc-markdown/spec/fixtures/kramdown/span/04_footnote/definitions.text`
has the same context-dependent empty footnote-definition fold.
