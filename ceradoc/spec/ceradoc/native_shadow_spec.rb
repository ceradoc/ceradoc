# frozen_string_literal: true

require 'json'

# Shadow lane for the Ruby native binding (#543): the Rust engine's
# parse/inflate/compile output must equal the pure-Ruby lane's output
# over every sealed AsciiDoc vector. Skipped when the extension is not
# built; REQUIRE_NATIVE=1 turns the skip into a hard failure (used by
# the dedicated native CI lane).
RSpec.describe 'Ceradoc::Native shadow lane' do
  vectors_root = File.expand_path(
    '../../../roundtrip/vectors/asciidoc/format-model', __dir__
  )

  around do |example|
    if Ceradoc::Native.available?
      example.run
    elsif ENV['REQUIRE_NATIVE'] == '1'
      raise 'ceradoc native extension missing but REQUIRE_NATIVE=1'
    else
      skip 'ceradoc native extension not built'
    end
  end

  let(:artifact) do
    File.read(Ceradoc::AsciiDoc::Parser::GrammarBackend::ARTIFACT_PATH)
  end

  def with_engine(artifact_json)
    engine = Ceradoc::Native::Engine.new(artifact_json)
    yield engine
  ensure
    engine&.close
  end

  def vector_files(root)
    Dir.glob(File.join(root, '**/*.json'))
  end

  it 'matches the sealed AsciiDoc format-model vectors' do
    files = vector_files(vectors_root)
    expect(files.size).to be >= 100

    with_engine(artifact) do |engine|
      failures = files.filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = JSON.parse(File.read(json_path))
        actual = JSON.parse(engine.parse_document(input))
        json_path unless actual == expected
      end

      expect(failures).to be_empty, failures.first(5).join("\n")
    end
  end

  it 'materializes the native JSON through the generated lutaml loader' do
    files = vector_files(vectors_root)
    failures = []

    with_engine(artifact) do |engine|
      files.each do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = Ceradoc::Native::Materializer.from_json('adoc', File.read(json_path))
        actual = engine.parse_document(input, Ceradoc::AsciiDoc::Model::Document)
        failures << json_path unless actual.is_a?(Ceradoc::AsciiDoc::Model::Document)
        failures << "#{json_path} (serialization)" unless actual.to_adoc == expected.to_adoc
      end
    end

    expect(failures).to be_empty, failures.first(5).join("\n")
  end

  it 'matches the sealed AsciiDoc -> CoreModel hub vectors' do
    hub_root = File.expand_path(
      '../../../roundtrip/vectors/asciidoc/hub', __dir__
    )
    files = vector_files(hub_root)
    expect(files.size).to eq(116)

    with_engine(artifact) do |engine|
      mismatches = files.filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = JSON.parse(File.read(json_path))
        actual_json = engine.parse_to_core(input)
        actual = Ceradoc::Native::Materializer.from_json('core', actual_json)
        json_path unless JSON.parse(actual.to_json) == expected
      end
      expect(mismatches).to be_empty, mismatches.first(5).join("\n")
    end
  end

  # Sealed hub vectors the pinned engine's AsciiDoc output does not reproduce,
  # each with the issue that tracks it. Every other vector is compared hard;
  # the ratchet example below fails when a listed vector starts agreeing, so
  # this list can only shrink. Never add an entry to make CI green.
  native_divergences = {}.freeze

  def vector_rel(json_path, root)
    json_path.delete_prefix("#{root}/").delete_suffix('.json')
  end

  # The first differing node of two JSON trees, with its path.
  def first_json_difference(actual, expected, path = '$')
    return nil if actual == expected

    if actual.is_a?(Hash) && expected.is_a?(Hash)
      (actual.keys | expected.keys).each do |key|
        next if actual[key] == expected[key]

        if actual.key?(key) && expected.key?(key)
          nested = first_json_difference(actual[key], expected[key], "#{path}.#{key}")
          return nested if nested
        else
          return "#{path}.#{key}: native=#{actual[key].inspect} ruby=#{expected[key].inspect}"
        end
      end
      nil
    elsif actual.is_a?(Array) && expected.is_a?(Array)
      [actual.size, expected.size].max.times do |index|
        next if actual[index] == expected[index]

        return "#{path}[#{index}]: native=#{actual[index].inspect} " \
               "ruby=#{expected[index].inspect}"
      end
      nil
    else
      "#{path}: native=#{actual.inspect} ruby=#{expected.inspect}"
    end
  end

  # The first differing byte of two texts, with the line it sits on.
  def first_byte_difference(actual, expected)
    offset = actual.chars.zip(expected.chars).index { |a, b| a != b } ||
             [actual.length, expected.length].min
    "line #{actual[0...offset].count("\n") + 1} at byte #{offset}: " \
      "native=#{actual[offset, 60].inspect} ruby=#{expected[offset, 60].inspect}"
  end

  def ruby_adoc_output(json_path)
    core = Ceradoc::Native::Materializer.from_json('core', File.read(json_path))
    Ceradoc::AsciiDoc::Serializer.serialize(
      Ceradoc::AsciiDoc::Transform::FromCoreModel.transform(core)
    )
  end

  it 'round-trips AsciiDoc text through the Rust FromCoreModel + serializer' do
    hub_root = File.expand_path('../../../roundtrip/vectors/asciidoc/hub', __dir__)
    files = vector_files(hub_root)
    expect(files.size).to eq(116)

    with_engine(artifact) do |engine|
      failures = files.reject { |p| native_divergences.key?(vector_rel(p, hub_root)) }
                      .filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = ruby_adoc_output(json_path)
        actual = engine.to_adoc(input)
        core_json_actual = engine.serialize_core_to_adoc(
          Ceradoc::Native::Materializer.from_json('core', File.read(json_path)).to_json
        )
        json_path unless actual == expected && core_json_actual == expected
      end
      expect(failures).to be_empty, failures.first(5).join("\n")
    end
  end

  it 'native divergences still diverge, so the list can only shrink' do
    hub_root = File.expand_path('../../../roundtrip/vectors/asciidoc/hub', __dir__)
    expect(native_divergences.keys.map { |rel| File.join(hub_root, "#{rel}.json") })
      .to all(satisfy { |path| File.exist?(path) })

    with_engine(artifact) do |engine|
      agreeing = native_divergences.keys.filter_map do |rel|
        json_path = File.join(hub_root, "#{rel}.json")
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = ruby_adoc_output(json_path)
        core_json = Ceradoc::Native::Materializer.from_json('core', File.read(json_path)).to_json
        rel if engine.to_adoc(input) == expected && engine.serialize_core_to_adoc(core_json) == expected
      end

      expect(agreeing).to eq([]), <<~TEXT
        these vectors now agree with the Ruby serializer — retire their entries:
          #{agreeing.join(', ')}
      TEXT
    end
  end

  it 'converts AsciiDoc to Markdown bytes-in/bytes-out identically to Ruby' do
    fixture_path = File.expand_path(
      '../fixtures/adoc_to_markdown_expected.json',
      __dir__
    )
    expected = JSON.parse(File.read(fixture_path))
    hub_root = File.expand_path('../../../roundtrip/vectors/asciidoc/hub', __dir__)

    with_engine(artifact) do |engine|
      failures = expected.filter_map do |rel, want|
        input = File.read(File.join(hub_root, "#{rel}.input"))
        actual = engine.convert_asciidoc_to_markdown(input)
        rel unless actual == want
      end
      expect(failures).to be_empty, failures.first(5).join("\n")
    end
  end

  it 'converts Markdown to AsciiDoc bytes-in/bytes-out identically to Ruby' do
    fixture_path = File.expand_path(
      '../fixtures/markdown_to_asciidoc_expected.json',
      __dir__
    )
    expected = JSON.parse(File.read(fixture_path))
    hub_root = File.expand_path('../../../roundtrip/vectors/markdown/hub', __dir__)

    with_engine(artifact) do |engine|
      failures = expected.filter_map do |rel, want|
        input = File.read(File.join(hub_root, "#{rel}.input"))
        rel unless engine.convert_markdown_to_asciidoc(input) == want
      end
      expect(failures).to be_empty, failures.join(', ')
    end

    rel = 'edge/paragraph-no-trailing-newline'
    input = File.read(File.join(hub_root, "#{rel}.input"))
    expect(Ceradoc.convert(input, from: :markdown, to: :asciidoc)).to eq(expected[rel])
  end

  it 'exposes the raw tree and inflate surfaces from the handle-backed engine' do
    input = "= Title\n\nhello world\n"
    with_engine(artifact) do |engine|
      raw = engine.parse_shape('document', input)
      actual = JSON.parse(engine.inflate(raw))
      expected = JSON.parse(engine.parse_document(input))

      expect(actual).to eq(expected)
      expect(raw).to include('document')
    end
  end

  it 'compiles both sealed grammars to the Ruby compiler semantics hash' do
    {
      'adoc' => [
        File.expand_path('../../grammar/ceradoc-adoc.parg', __dir__),
        File.expand_path('../../grammar/ceradoc-adoc.artifact.json', __dir__),
        Ceradoc::AsciiDoc::Parser::GrammarBackend
      ],
      'markdown' => [
        File.expand_path('../../grammar/ceradoc-markdown.parg', __dir__),
        File.expand_path('../../grammar/ceradoc-markdown.artifact.json', __dir__),
        Ceradoc::Markdown::Parser::Grammar
      ]
    }.each do |label, (parg_path, artifact_path, backend)|
      bindings = JSON.parse(File.read(artifact_path))['model_bindings']
      native = JSON.parse(
        Ceradoc::Native.compile_artifact(File.read(parg_path), JSON.generate(bindings))
      )
      ruby = JSON.parse(backend.compile_source)

      expect(native['semantics_hash']).to eq(ruby['semantics_hash']), label
      expect(native['source_hash']).to eq(ruby['source_hash']), label
    end
  end

  it 'rejects unknown engine handles' do
    closed = Ceradoc::Native::Engine.new(artifact)
    closed.close
    expect { closed.parse_document('x') }
      .to raise_error(RuntimeError, /engine handle is closed/)
    expect { Ceradoc::Native.release_engine(0) }.not_to raise_error
  end

  it 'releases handles back to zero' do
    before = Ceradoc::Native.engine_count
    with_engine(artifact) do |_engine|
      expect(Ceradoc::Native.engine_count).to eq(before + 1)
    end
    expect(Ceradoc::Native.engine_count).to eq(before)
  end

  it 'materializes byte-identical model trees through the wire materializer' do
    with_engine(artifact) do |engine|
      files = vector_files(vectors_root)
      mismatches = files.filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = Ceradoc::Native::Materializer.from_json('adoc', File.read(json_path))
        actual = Ceradoc::Native::Materializer.from_json('adoc', engine.parse_document(input))
        json_path unless actual.to_json == expected.to_json
      end
      expect(mismatches).to be_empty, mismatches.first(5).join("\n")
    end
  end

  it 'routes the default AsciiDoc parse and parse_to_core lanes through the native engine' do
    input = "= Title\n\nhello *world*\n"
    parsed = Ceradoc::AsciiDoc.parse(input)
    expect(parsed.class).to eq(Ceradoc::AsciiDoc::Model::Document)
    expect(parsed.to_adoc).to include('hello *world*')

    core = Ceradoc::AsciiDoc.parse_to_core(input)
    expect(core.class).to eq(Ceradoc::CoreModel::DocumentElement)
    expect(core.to_json).to include('"type":"DocumentElement"')
  end

  context 'with the Markdown engine' do
    md_root = File.expand_path(
      '../../../roundtrip/vectors/markdown/format-model', __dir__
    )
    md_hub_root = File.expand_path('../../../roundtrip/vectors/markdown/hub', __dir__)

    it 'matches the sealed Markdown format-model vectors' do
      files = vector_files(md_root)
      expect(files.size).to eq(250)

      mismatches = files.filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = JSON.parse(File.read(json_path))
        actual = JSON.parse(Ceradoc::Native.parse_markdown(input))
        json_path unless actual == expected
      end
      expect(mismatches).to be_empty, mismatches.first(5).join("\n")
    end

    it 'materializes byte-identical Markdown model trees' do
      files = vector_files(md_root)
      mismatches = files.filter_map do |json_path|
        input = File.read(json_path.sub(/\.json\z/, '.input'))
        expected = JSON.parse(File.read(json_path))
        actual = Ceradoc::Native::Materializer.from_json(
          'md', Ceradoc::Native.parse_markdown(input)
        )
        json_path unless JSON.parse(actual.to_json) == expected
      end
      expect(mismatches).to be_empty, mismatches.first(5).join("\n")
    end

    it 'serializes every sealed Markdown format-model vector identically' do
      fixture = File.expand_path(
        '../fixtures/markdown_serialized.json', __dir__
      )
      expected = JSON.parse(File.read(fixture))
      failures = expected.filter_map do |rel, want|
        model_json = File.read(File.join(md_root, rel))
        actual = Ceradoc::Native.serialize_markdown_model(model_json)
        rel unless actual == want
      end
      expect(failures).to be_empty, failures.first(5).join("\n")
    end

    it 'matches the Ruby Markdown -> CoreModel transform for every sealed hub vector' do
      files = vector_files(md_root)
      mismatches = files.filter_map do |json_path|
        rel = json_path.delete_prefix("#{md_root}/")
        expected = JSON.parse(File.read(File.join(md_hub_root, rel)))
        actual = JSON.parse(Ceradoc::Native.md_to_core(File.read(json_path)))
        rel unless actual == expected
      end
      expect(mismatches).to be_empty, mismatches.first(5).join("\n")
    end

    it 'matches the Ruby CoreModel -> Markdown transform for every sealed hub vector' do
      fixture = File.expand_path(
        '../fixtures/markdown_from_core.json', __dir__
      )
      expected = JSON.parse(File.read(fixture))
      failures = expected.filter_map do |rel, want|
        core_json = File.read(File.join(md_hub_root, rel))
        actual = JSON.parse(Ceradoc::Native.md_from_core(core_json))
        rel unless actual == want
      end
      expect(failures).to be_empty, failures.first(5).join("\n")
    end

    it 'routes the default Markdown parse, serialize, and parse_to_core lanes through the native engine' do
      input = "# Title\n\nhello *world*\n"

      parsed = Ceradoc::Markdown.parse(input)
      expect(parsed.class).to eq(Ceradoc::Markdown::Document)
      expect(parsed.to_json).to eq(Ceradoc::Native.parse_markdown_model(input).to_json)
      expect(Ceradoc::Markdown.serialize(parsed)).to eq(
        Ceradoc::Markdown::Serializer.serialize(parsed, {})
      )

      core = Ceradoc::Markdown.parse_to_core(input)
      expect(core.class).to eq(Ceradoc::CoreModel::DocumentElement)
      expect(core.to_json).to eq(
        Ceradoc::Native.md_to_core_model(Ceradoc::Native.parse_markdown_model(input)).to_json
      )
    end
  end

  # The LaTeX, Selagraph and reStructuredText bindings lanes
  # (ceradoc/ceradoc-rs#30, ceradoc/ceradoc-rs#31): each artifact carries a
  # `model_bindings` table, so `Ceradoc::Native::Engine` accepts it and
  # produces the same wire JSON the Ruby `Ceradoc::Latex.parse` /
  # `Ceradoc::Selagraph.parse` / `Ceradoc::Rst.parse` lanes seal into the
  # vectors.
  {
    'latex' => [
      Ceradoc::Latex::Parser::ARTIFACT_PATH,
      Ceradoc::Latex::Model::Document,
      27
    ],
    'selagraph' => [
      Ceradoc::Selagraph::Parser::ARTIFACT_PATH,
      Ceradoc::Selagraph::Model::Document,
      28
    ],
    'rst' => [
      Ceradoc::Rst::Parser::ARTIFACT_PATH,
      Ceradoc::Rst::Model::Document,
      38
    ]
  }.each do |label, (artifact_path, model_class, vector_count)|
    describe "the #{label} bindings lane" do
      let(:artifact) { File.read(artifact_path) }

      let(:lane_vectors) do
        File.expand_path("../../../roundtrip/vectors/#{label}/format-model", __dir__)
      end

      # No divergence list: the last one was the PSV table row a `//` note
      # used to swallow on the Ruby PARG lane (ceradoc/ceradoc-ruby#669), and
      # it retired when `table_rows` gave the note its own row-loop item, so
      # the two engines read the rule the same way. Every vector in the lane
      # is compared hard below — never reintroduce an exclusion to make CI
      # green.

      it 'carries a model_bindings table the engine accepts' do
        table = JSON.parse(artifact).fetch('model_bindings')
        expect(table.fetch('version')).to eq('1.2')
        expect(table.fetch('rules')).not_to be_empty

        # The engine rejected both artifacts before this table existed:
        # "artifact carries no model_bindings table".
        with_engine(artifact) { |engine| expect(engine.handle).to be_a(Integer) }
      end

      it "matches every sealed #{label} format-model vector" do
        files = vector_files(lane_vectors)
        expect(files.size).to eq(vector_count)

        with_engine(artifact) do |engine|
          failures = files.filter_map do |json_path|
            input = File.read(json_path.sub(/\.json\z/, '.input'))
            expected = JSON.parse(File.read(json_path))
            actual = JSON.parse(engine.parse_document(input))
            vector_rel(json_path, lane_vectors) unless actual == expected
          end

          expect(failures).to be_empty, failures.first(5).join("\n")
        end
      end

      it "materializes the #{label} wire through the generated lutaml loader" do
        files = vector_files(lane_vectors)
        serializer = Ceradoc.const_get(label.capitalize)

        with_engine(artifact) do |engine|
          failures = files.filter_map do |json_path|
            input = File.read(json_path.sub(/\.json\z/, '.input'))
            expected = Ceradoc::Native::Materializer.from_json(label, File.read(json_path))
            actual = engine.parse_document(input, model_class)
            next "#{json_path}: loaded as #{actual.class}" unless actual.is_a?(model_class)

            rel = vector_rel(json_path, lane_vectors)
            rel unless serializer.serialize(actual) == serializer.serialize(expected)
          end

          expect(failures).to be_empty, failures.first(5).join("\n")
        end
      end

      hub_root = File.expand_path("../../../roundtrip/vectors/#{label}/hub", __dir__)
      hub_count = label == 'selagraph' ? 28 : 27
      hub_serializer = label == 'latex' ? Ceradoc::Latex : Ceradoc::Selagraph

      # The lane's engine surface, selected once per label so the examples
      # below read the same for both.
      lane_parse_to_core = lambda do |engine, input|
        label == 'latex' ? engine.parse_latex_to_core(input) : engine.parse_selagraph_to_core(input)
      end
      lane_serialize_core = lambda do |engine, core_json|
        if label == 'latex'
          engine.serialize_core_to_latex(core_json)
        else
          engine.serialize_core_to_selagraph(core_json)
        end
      end
      lane_to_text = lambda do |engine, input|
        label == 'latex' ? engine.to_latex(input) : engine.to_selagraph(input)
      end

      # Sealed hub vectors whose end-to-end bytes the Rust lane does not
      # reproduce, each with the issue that tracks it. Compared hard by the
      # ratchet below; the ratchet fails when a listed vector starts
      # agreeing, so this list can only shrink. Never add an entry to make
      # CI green.
      let(:hub_divergences) { [] }

      it "matches the Ruby #{label} -> CoreModel transform for every sealed hub vector" do
        files = vector_files(hub_root)
        expect(files.size).to eq(hub_count)

        with_engine(artifact) do |engine|
          failures = files.filter_map do |json_path|
            rel = vector_rel(json_path, hub_root)
            next if lane_divergences.any? { |divergent| rel == divergent }

            expected = JSON.parse(File.read(json_path))
            actual = JSON.parse(
              lane_parse_to_core.call(engine, File.read(json_path.sub(/\.json\z/, '.input')))
            )
            "#{rel} at #{first_json_difference(actual, expected)}" unless actual == expected
          end

          expect(failures).to be_empty, failures.first(5).join("\n")
        end
      end

      it "serializes the #{label} hub vectors identically to Ruby" do
        files = vector_files(hub_root)
        expect(files.size).to eq(hub_count)

        with_engine(artifact) do |engine|
          failures = files.filter_map do |json_path|
            rel = vector_rel(json_path, hub_root)
            core = Ceradoc::Native::Materializer.from_json('core', File.read(json_path))
            expected = hub_serializer.serialize(core)
            actual = lane_serialize_core.call(engine, core.to_json)
            next if actual == expected

            "#{rel}: #{first_byte_difference(actual, expected)}"
          end

          expect(failures).to be_empty, failures.first(5).join("\n")
        end
      end

      it "round-trips #{label} text to the sealed canonical bytes" do
        files = vector_files(hub_root)
        compared = files.reject do |path|
          rel = vector_rel(path, hub_root)
          lane_divergences.include?(rel) || hub_divergences.include?(rel)
        end

        with_engine(artifact) do |engine|
          failures = compared.filter_map do |json_path|
            rel = vector_rel(json_path, hub_root)
            expected = hub_serializer.serialize(
              Ceradoc::Native::Materializer.from_json('core', File.read(json_path))
            )
            actual = lane_to_text.call(engine, File.read(json_path.sub(/\.json\z/, '.input')))
            next if actual == expected

            "#{rel}: #{first_byte_difference(actual, expected)}"
          end

          expect(failures).to be_empty, failures.first(5).join("\n")
        end
      end

      # The ratchet: a listed divergence that starts agreeing fails here, so
      # the list can only shrink.
      it 'hub divergences still diverge, so the list can only shrink' do
        with_engine(artifact) do |engine|
          hub_divergences.each do |rel|
            json_path = File.join(hub_root, "#{rel}.json")
            expected = hub_serializer.serialize(
              Ceradoc::Native::Materializer.from_json('core', File.read(json_path))
            )
            actual = lane_to_text.call(engine, File.read(json_path.sub(/\.json\z/, '.input')))
            expect(actual).not_to eq(expected), "#{rel} now agrees: retire it"
          end
        end
      end
    end
  end
end
