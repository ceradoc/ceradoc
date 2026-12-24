# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe Ceradoc::NativeMarkup do
  let(:asciidoc_source) do
    <<~ADOC
      ＝　日本語

      ＝＝　節

      。推奨事項

      ＊強調＊ と ｀コード｀

      ・　項目

      【source、ruby】

      「ソース、ruby」

      link:https://example.com【例】

      〚〚id〛〛

      段落1

      段落2

      ｜＝＝＝
      ｜甲 ｜乙
      ｜＝＝＝
    ADOC
  end

  let(:asciidoc_expected) do
    <<~ADOC
      = 日本語

      == 節

      .推奨事項

      *強調* と `コード`

      * 項目

      [source,ruby]

      [ソース,ruby]

      link:https://example.com[例]

      [[id]]

      段落1

      段落2

      |===
      |甲 |乙
      |===
    ADOC
  end

  let(:markdown_source) do
    <<~MD
      ＃　見出し

      ＞　引用

      ・　項目

      １．　一

      ～～～ruby
      puts "＊x＊"
      ～～～

      ｜ 甲 ｜ 乙 ｜
      ｜ －－－ ｜ －－－ ｜
      ｜ １ ｜ ２ ｜

      ［リンク］（https://example.com）

      ＊強調＊
    MD
  end

  let(:markdown_expected) do
    <<~MD
      # 見出し

      > 引用

      * 項目

      1. 一

      ~~~ruby
      puts "＊x＊"
      ~~~

      | 甲 | 乙 |
      | --- | --- |
      | １ | ２ |

      [リンク](https://example.com)

      *強調*
    MD
  end

  it 'normalizes native AsciiDoc markup at markup positions' do
    expect(described_class.normalize(asciidoc_source, format: :asciidoc, profile: :cjk))
      .to eq(asciidoc_expected)
  end

  it 'normalizes native Markdown markup at markup positions' do
    expect(described_class.normalize(markdown_source, format: :markdown, profile: :cjk))
      .to eq(markdown_expected)
  end

  it 'preserves literal CJK prose punctuation and verbatim block content' do
    source = <<~ADOC
      中文，句子。「引用」《書》。

      ーーーー
      ＊そのまま＊　，。
      ーーーー
    ADOC
    expected = <<~ADOC
      中文，句子。「引用」《書》。

      ----
      ＊そのまま＊　，。
      ----
    ADOC

    expect(described_class.normalize(source, format: :asciidoc, profile: :cjk)).to eq(expected)
  end

  it 'parses native AsciiDoc through Ceradoc.parse' do
    source = <<~ADOC
      ＝　日本語

      ＝＝　節

      ＊強調＊ と ｀コード｀

      ・　項目

      ｜＝＝＝
      ｜甲 ｜乙
      ｜丙 ｜丁
      ｜＝＝＝
    ADOC
    core = Ceradoc.parse(source, format: :asciidoc, markup_profile: :cjk)
    section = core.children.grep(Ceradoc::CoreModel::SectionElement).first
    html = Ceradoc.serialize(core, to: :html)

    expect(core.title).to eq('日本語')
    expect(section.title).to eq('節')
    expect(html).to include('<strong>強調</strong>')
    expect(html).to include('<code>コード</code>')
    expect(html).to include('<li>項目</li>')
    expect(html).to include('<th>甲</th>')
    expect(html).to include('<td>丙</td>')
  end

  it 'parses native Markdown through Ceradoc.parse' do
    source = <<~MD
      ＃　見出し

      ＊強調＊ と ｀コード｀

      ・　項目

      ［リンク］（https://example.com）
    MD
    core = Ceradoc.parse(source, format: :markdown, markup_profile: :cjk)
    section = core.children.grep(Ceradoc::CoreModel::SectionElement).first
    html = Ceradoc.serialize(core, to: :html)

    expect(section.title).to eq('見出し')
    expect(html).to include('<em>強調</em>')
    expect(html).to include('<code>コード</code>')
    expect(html).to include('<li>項目</li>')
    expect(html).to include('<a href="https://example.com">リンク</a>')
  end

  it 'forwards markup_profile through convert, parse_file and direct format calls' do
    Dir.mktmpdir do |dir|
      adoc_path = File.join(dir, 'doc.adoc')
      md_path = File.join(dir, 'doc.md')
      File.write(adoc_path, "＝　日本語\n\n本文。\n")
      File.write(md_path, "＃　見出し\n\n＊強調＊\n")

      html = Ceradoc.convert("＝　日本語\n\n本文。\n",
                             from: :asciidoc, to: :html, markup_profile: :cjk)
      file_core = Ceradoc.parse_file(adoc_path, markup_profile: :cjk)
      md_core = Ceradoc::Markdown.parse_to_core("＃　見出し\n\n＊強調＊\n",
                                                markup_profile: :cjk)
      adoc_core = Ceradoc::AsciiDoc.parse_to_core("＝　日本語\n\n本文。\n",
                                                  markup_profile: :cjk)

      expect(html).to include('<h1>日本語</h1>')
      expect(file_core.title).to eq('日本語')
      expect(md_core.children.grep(Ceradoc::CoreModel::SectionElement).first.title).to eq('見出し')
      expect(adoc_core.title).to eq('日本語')
    end
  end

  it 'treats native-space-only lines as blank paragraph separators' do
    native_space = 0x3000.chr(Encoding::UTF_8)
    source = "段落1\n#{native_space}\n段落2\n"

    expect(described_class.normalize(source, format: :asciidoc, profile: :cjk))
      .to eq("段落1\n\n段落2\n")
  end

  it 'normalizes native attribute entries, braces, ordered lists and table alignment' do
    adoc = "：toc：　macro\n\n属性 ｛attr｝\n"
    markdown = "1、項目\n２．　項目\n\n｜ 甲 ｜ 乙 ｜\n｜ ：－－－ ｜ －－－： ｜\n"

    expect(described_class.normalize(adoc, format: :asciidoc, profile: :cjk))
      .to eq(":toc: macro\n\n属性 {attr}\n")
    expect(described_class.normalize(markdown, format: :markdown, profile: :cjk))
      .to eq("1. 項目\n2. 項目\n\n| 甲 | 乙 |\n| :--- | ---: |\n")
  end

  it 'treats the canonical profile as a no-op and rejects unknown profiles' do
    source = "＝　日本語\n\n本文。\n"

    expect(described_class.normalize(source, format: :asciidoc, profile: :canonical)).to eq(source)
    expect { described_class.resolve(:unknown) }
      .to raise_error(Ceradoc::NativeMarkup::UnknownProfileError)
  end
end
