# frozen_string_literal: true

require 'spec_helper'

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
end
