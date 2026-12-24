# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'tmpdir'

RSpec.describe Ceradoc::Cham do
  let(:source) do
    <<~CHAM
      ---
      id: 85
      title: 小池
      date:
        dynasty: 宋
      genre: poetry
      ---

      {1}泉眼{/1}無聲{2}惜{/2}細流，


      ## 注釋

      {1} meaning [泉眼][泉水的出口。]

      {1} pron type:pinyin lang:cmn [quán yǎn]

      @verse:0:1-2 commentary [
      註釋內容。
      ]
    CHAM
  end

  it 'parses one typed model for both CHAM representations' do
    model = described_class.parse(source)
    expect(model.frontmatter.title).to eq('小池')
    expect(model.text_blocks.first.text).to eq('泉眼無聲惜細流，')
    expect(model.markers.map { |m| [m.id, m.offset, m.length, m.text] })
      .to eq([[1, 0, 2, '泉眼'], [2, 4, 1, '惜']])
    expect(model.sections.first.name).to eq('注釋')
    expect(model.sections.first.entries.first.value).to eq('泉水的出口。')
    expect(model.sections.first.entries.last.value).to include('註釋內容。')
  end

  it 'serializes both native representations from the same model' do
    model = described_class.parse(source)
    markdown = described_class.serialize(model)
    adoc = described_class.serialize(model, representation: 'adoc')

    expect(markdown).to include('## 注釋')
    expect(adoc).to include('== 注釋')
    expect(described_class.parse(markdown).text_blocks.first.text).to eq('泉眼無聲惜細流，')
    expect(described_class.parse(adoc, representation: 'adoc').sections.first.name).to eq('注釋')
  end

  it 'bridges annotations into CoreModel as typed spans' do
    core = Ceradoc.parse(source, format: :cham)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.annotations.map(&:kind)).to eq(%w[meaning pron commentary])
    expect(core.annotations.first).to be_a(Ceradoc::CoreModel::AnnotationSpan)
    rebuilt = described_class.serialize(core)
    expect(rebuilt).to include('注釋')
  end

  it 'normalizes declarative CJK marker aliases into the shared CHAM model' do
    cjk = "---\nid: 1\ntitle: 試\ngenre: prose\n---\n\n【1】文字【/1】\n"
    model = described_class.parse(cjk, markup_profile: :cjk)
    expect(model.text_blocks.first.text).to eq('文字')
    expect(model.markers.first.text).to eq('文字')
  end

  it 'validates marker references through the format-level validator' do
    broken = source.sub('{1}泉眼{/1}', '{9}泉眼{/9}')
    diagnostics = described_class.validate(described_class.parse(broken))
    expect(diagnostics.map(&:code)).to include('CHAM005')
  end

  it 'preserves text-quoted targets and era metadata through the CoreModel bridge' do
    text = <<~CHAM
      ---
      id: 9
      title: 題
      genre: prose
      ---

      正文。

      ## 注釋
      @eraCode: SR
      @[正文] commentary [釋文]
    CHAM
    core = Ceradoc.parse(text, format: :cham)
    expect(core.annotations.first.target).to eq('@[正文]')
    expect(core.annotations.first.era_code).to eq('SR')
    rebuilt = described_class.serialize(core)
    expect(rebuilt).to include('@[正文] commentary [釋文]')
    expect(rebuilt).to include('@eraCode: SR')
  end

  it 'does not confuse a target-first annotation entry with section metadata' do
    text = <<~CHAM
      ---
      id: 1
      title: 題
      genre: prose
      ---

      正文。

      ## 注釋
      @title commentary [題解]

      @verse:1:0-1 commentary [首句註]
    CHAM
    model = described_class.parse(text)
    entries = model.sections.first.entries
    expect(entries.map(&:kind)).to eq(%w[commentary commentary])
    expect(entries.map { |entry| entry.target.type }).to eq(%w[title verse])
    expect(entries.first.value).to eq('題解')
  end

  it 'round-trips annotation section era_code metadata' do
    text = <<~CHAM
      ---
      id: 1
      title: 題
      genre: prose
      ---

      正文。

      ## 注釋
      @eraCode: SR
      @nature: zhu
      @title commentary [題解]
    CHAM
    model = described_class.parse(text)
    section = model.sections.first
    expect(section.meta.era_code).to eq('SR')
    expect(section.meta.nature).to eq('zhu')
    roundtripped = described_class.parse(described_class.serialize(model))
    expect(roundtripped.sections.first.meta.era_code).to eq('SR')
    expect(roundtripped.sections.first.entries.first.target.type).to eq('title')
  end

  it 'round-trips primary, secondary and part frontmatter through mappings' do
    primary = <<~CHAM
      ---
      id: 7
      title: 詩
      title-en: Poem
      contributors:
        - ref: p1
          role: author
          title: 作者
      date:
        dynasty: 唐
        era: 開元
        eraCode: KYZ
        era_year: 10
        iso: 722
      genre: poetry
      source:
        text: 全唐詩
        textRef: qts
        pieceRef: 3
        relation: standalone
        range:
          start: 1
          end: 2
      hierarchy:
        - level: 卷
          index: 1
          label: 一
      ---

      正文。
    CHAM
    model = described_class.parse(primary)
    expect(model.frontmatter.contributors.first.ref).to eq('p1')
    expect(model.frontmatter.date.era_code).to eq('KYZ')
    expect(model.frontmatter.source.range.end).to eq('2')
    expect(model.frontmatter.hierarchy.first.level).to eq('卷')
    serialized = described_class.serialize(model)
    expect(described_class.parse(serialized).frontmatter.title_en).to eq('Poem')

    secondary = "---\nbase: 7\ncontributor: p2\nrole: annotator\nnature: zhu\n---\n\n正文。\n"
    expect(described_class.parse(described_class.parse(secondary).then { |m| described_class.serialize(m) })
      .frontmatter.type).to eq('secondary')

    part = "---\npart: 2\ngroup: 卷\ntitle: 卷二\n---\n\n正文。\n"
    expect(described_class.parse(part).frontmatter.type).to eq('part')
  end

  it 'parses cham.md and cham.adoc files into the same typed model shape' do
    Dir.mktmpdir do |dir|
      md_path = File.join(dir, 'piece.cham.md')
      adoc_path = File.join(dir, 'piece.cham.adoc')
      File.write(md_path, source)
      File.write(adoc_path, source.sub('## 注釋', '== 注釋'))

      expect(Ceradoc.detect_format(md_path)).to eq(:cham)
      expect(Ceradoc.detect_format(adoc_path)).to eq(:cham)

      md_model = described_class.parse_file(md_path)
      adoc_model = described_class.parse_file(adoc_path)
      expect(md_model.representation).to eq('markdown')
      expect(adoc_model.representation).to eq('adoc')
      expect(adoc_model.markers.map { |m| [m.id, m.offset, m.length, m.text] })
        .to eq(md_model.markers.map { |m| [m.id, m.offset, m.length, m.text] })
      expect(adoc_model.sections.first.entries.map(&:value))
        .to eq(md_model.sections.first.entries.map(&:value))

      expect(Ceradoc.parse_file(md_path)).to be_a(Ceradoc::CoreModel::DocumentElement)
      expect(Ceradoc.parse_file(adoc_path)).to be_a(Ceradoc::CoreModel::DocumentElement)
    end
  end

  it 'serializes either CHAM representation through Ceradoc.serialize' do
    model = described_class.parse(source)
    markdown = Ceradoc.serialize(model, to: :cham)
    adoc = Ceradoc.serialize(model, to: :cham, representation: 'adoc')

    expect(markdown).to include('## 注釋')
    expect(adoc).to include('== 注釋')
  end

  it 'preserves markers, frontmatter, configuration and annotation metadata through CoreModel' do
    text = <<~CHAM
      ---
      id: 7
      title: 詩
      title-en: Poem
      contributors:
        - ref: p1
          role: author
          title: 作者
      date:
        dynasty: 唐
        era: 開元
        eraCode: KYZ
      genre: poetry
      source:
        text: 全唐詩
        textRef: qts
        pieceRef: 3
        range:
          start: 1
          end: 2
      hierarchy:
        - level: 卷
          index: 1
          label: 一
      book:
        id: bk
        title: 唐詩
        layers:
          - name: base
            order: 0
      layers:
        - name: local
          order: 1
      ---

      {1}泉眼{/1}無聲{2}惜{/2}細流，

      ## 注釋
      @eraCode: SR
      @nature: zhu
      @[正文] commentary [釋文]
    CHAM
    core = Ceradoc.parse(text, format: :cham)
    rebuilt = described_class.parse(Ceradoc.serialize(core, to: :cham))

    expect(rebuilt.text_blocks.first.text).to eq('泉眼無聲惜細流，')
    expect(rebuilt.markers.map { |m| [m.id, m.offset, m.length, m.text] })
      .to eq([[1, 0, 2, '泉眼'], [2, 4, 1, '惜']])
    expect(rebuilt.frontmatter.title_en).to eq('Poem')
    expect(rebuilt.frontmatter.contributors.first.ref).to eq('p1')
    expect(rebuilt.frontmatter.date.era_code).to eq('KYZ')
    expect(rebuilt.frontmatter.source.text_ref).to eq('qts')
    expect(rebuilt.frontmatter.source.range.end).to eq('2')
    expect(rebuilt.frontmatter.hierarchy.first.level).to eq('卷')
    expect(rebuilt.book.title).to eq('唐詩')
    expect(rebuilt.book.layers.map(&:name)).to eq(['base'])
    expect(rebuilt.layers.map(&:name)).to eq(['local'])
    section = rebuilt.sections.first
    expect(section.meta.era_code).to eq('SR')
    expect(section.meta.nature).to eq('zhu')
    expect(section.entries.first.target).to be_a(Ceradoc::Cham::Model::AnnotationTarget)
    expect(section.entries.first.target.quote).to eq('正文')
  end

  it 'reports malformed markers, brackets and targets with source locations' do
    text = <<~CHAM
      ---
      id: 1
      title: 題
      genre: prose
      ---

      {1}abc

      ## 注釋
      @bogus commentary [題解]

      {1} meaning [opened
    CHAM
    model = described_class.parse(text)
    diagnostics = described_class.validate(model)
    codes = diagnostics.map(&:code)

    expect(codes).to include('CHAM007', 'CHAM008', 'CHAM009')
    expect(diagnostics.select { |d| %w[CHAM007 CHAM008 CHAM009].include?(d.code) }.map(&:line))
      .to all(be_a(Integer))
    expect(diagnostics.select { |d| %w[CHAM007 CHAM008 CHAM009].include?(d.code) }.map(&:column))
      .to all(be_a(Integer))
  end

  it 'tokenizes through the sealed CHAM PARG artifact' do
    expect(File).to exist(described_class::Parser::ARTIFACT_PATH)
    artifact = Parsanol::PARG::Artifact.load(described_class::Parser::ARTIFACT_PATH)
    raw = artifact.parse('document', source)
    expect(raw.map { |entry| entry.values.first.to_s }.join).to eq(source)
  end

  it 'keeps the sealed CHAM PARG artifact in sync with the grammar source' do
    skip 'native extension unavailable' unless Ceradoc::Native.available?

    compiled = JSON.parse(
      Ceradoc::Native.compile_artifact(File.read(described_class::Parser::SOURCE_PATH), nil)
    )
    committed = JSON.parse(File.read(described_class::Parser::ARTIFACT_PATH))
    expect(compiled['semantics_hash']).to eq(committed['semantics_hash'])
    expect(compiled['source_hash']).to eq(committed['source_hash'])
  end

  it 'resolves book inheritance, layers, parts and registry references explicitly' do
    base_text = <<~CHAM
      ---
      id: base-piece
      title: 底本
      genre: poetry
      book:
        id: bk
        title: 唐詩
        layers:
          - name: base
            order: 0
          - name: notes
            order: 1
            parent: base
        parts:
          - id: p2
            part: 2
            order: 2
          - id: p1
            part: 1
            order: 1
        registries:
          - id: reg1
            name: works
            entries:
              - key: qts
                value: 全唐詩
      ---

      正文。
    CHAM
    secondary_text = <<~CHAM
      ---
      base: base-piece
      id: s1
      title: 注
      layers:
        - name: local
          order: 2
      ---

      注文。

      ## 注釋
      @title commentary registry:works.qts [題解]
    CHAM
    part1 = "---\nid: p1\npart: 1\ntitle: 卷一\n---\n\n一。\n"
    part2 = "---\nid: p2\npart: 2\ntitle: 卷二\n---\n\n二。\n"
    base = described_class.parse(base_text)
    secondary = described_class.parse(secondary_text)
    parts = [described_class.parse(part2), described_class.parse(part1)]

    resolved = described_class.resolve(secondary, pieces: [base], parts: parts)

    expect(resolved.frontmatter.type).to eq('secondary')
    expect(resolved.frontmatter.genre).to eq('poetry')
    expect(resolved.book.title).to eq('唐詩')
    expect(resolved.layers.map(&:name)).to eq(%w[base notes local])
    expect(resolved.parts.map { |part| part.frontmatter.id }).to eq(%w[p1 p2])
    param = resolved.sections.first.entries.first.params.first
    expect(param.resolved_value).to eq('全唐詩')
    expect(secondary.layers.map(&:name)).to eq(['local'])
    expect(secondary.sections.first.entries.first.params.first.resolved_value).to be_nil
  end
end
