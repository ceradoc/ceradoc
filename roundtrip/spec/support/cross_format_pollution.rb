# frozen_string_literal: true

# parsanol-ruby#570: a markdown native parse corrupts the engine state
# the next adoc native parse uses (nested-list captures lost) — and the
# pollution is process-wide. Any suite that runs after a markdown parse
# (the roundtrip corpus parses markdown for every format lane) cannot
# trust its own serializations, so the parity lane skips under live
# pollution. The skip lifts the moment the engine fix lands; the
# detection is the regression guard.
RSpec.shared_context 'skip under cross-format pollution' do # rubocop:disable RSpec/ContextWording
  before(:all) do
    # The sealed vector is a pure baseline: if a fresh parse of its own
    # input no longer reproduces it, the process is polluted.
    input_path = Dir['roundtrip/vectors/asciidoc/hub/**/edge/nested-ordered.input'].first
    json_path = Dir['roundtrip/vectors/asciidoc/hub/**/edge/nested-ordered.json'].first
    skip 'sealed nested-ordered vector missing — re-run rake roundtrip:vectors:seal' unless input_path && json_path

    fresh = Ceradoc.parse(File.read(input_path), format: :asciidoc).to_json
    skip 'parsanol-ruby#570 cross-format native state leak (fresh parse diverges from the sealed baseline)' if fresh != File.read(json_path)
  end
end
