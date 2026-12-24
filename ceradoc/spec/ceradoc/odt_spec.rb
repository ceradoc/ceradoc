# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'stringio'
require 'zlib'

RSpec.describe Ceradoc::Odt do
  def build_zip(entries)
    io = StringIO.new
    io.binmode
    central = []
    entries.each do |name, content|
      name_bytes = name.b
      data = content.b
      crc = Zlib.crc32(data)
      deflater = Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS)
      compressed = deflater.deflate(data, Zlib::FINISH)
      deflater.close
      offset = io.pos
      io.write(["PK\x03\x04".b, 20, 0, 8, 0, 0, crc,
                compressed.bytesize, data.bytesize, name_bytes.bytesize,
                0].pack('a4vvvvvVVVvv'))
      io.write(name_bytes)
      io.write(compressed)
      central << [name_bytes, crc, compressed.bytesize, data.bytesize, offset]
    end
    cd_start = io.pos
    central.each do |name_bytes, crc, csize, usize, offset|
      io.write(["PK\x01\x02".b, 20, 20, 0, 8, 0, 0, crc, csize, usize,
                name_bytes.bytesize, 0, 0, 0, 0, 0, offset].pack('a4vvvvvvVVVvvvvvVV'))
      io.write(name_bytes)
    end
    cd_size = io.pos - cd_start
    io.write(["PK\x05\x06".b, 0, 0, central.size, central.size, cd_size,
              cd_start, 0].pack('a4vvvvVVv'))
    io.string
  end

  def content_xml(extra: '')
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <office:document-content
        xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
        xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
        xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
        xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"
        xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"
        xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
        xmlns:xlink="http://www.w3.org/1999/xlink">
        <office:automatic-styles>
          <style:style style:name="Bold" style:family="text">
            <style:text-properties fo:font-weight="bold"/>
          </style:style>
          <style:style style:name="Italic" style:family="text">
            <style:text-properties fo:font-style="italic"/>
          </style:style>
          <style:style style:name="PL" style:family="paragraph"/>
          <text:list-style style:name="Ordered">
            <text:list-level-style-number text:level="1"/>
          </text:list-style>
        </office:automatic-styles>
        <office:body>
          <office:text>
            <text:h text:outline-level="1">Heading One</text:h>
            <text:p text:style-name="PL">Hello <text:span text:style-name="Bold">bold</text:span>
              and <text:span text:style-name="Italic">italic</text:span>
              and <text:a xlink:href="https://example.org">link</text:a>.#{extra}<text:note><text:note-body><text:p>Footnote text.</text:p></text:note-body></text:note></text:p>
            <text:list text:style-name="Ordered">
              <text:list-item><text:p>First</text:p></text:list-item>
              <text:list-item><text:p>Second</text:p></text:list-item>
            </text:list>
            <table:table>
              <table:table-header-rows>
                <table:table-row>
                  <table:table-cell><text:p>Name</text:p></table:table-cell>
                  <table:table-cell><text:p>Value</text:p></table:table-cell>
                </table:table-row>
              </table:table-header-rows>
              <table:table-row>
                <table:table-cell><text:p>Alpha</text:p></table:table-cell>
                <table:table-cell><text:p>1</text:p></table:table-cell>
              </table:table-row>
            </table:table>
            <text:p><draw:frame><draw:image xlink:href="Pictures/plot.png"/></draw:frame></text:p>
          </office:text>
        </office:body>
      </office:document-content>
    XML
  end

  def meta_xml
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <office:document-meta
        xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
        xmlns:dc="http://purl.org/dc/elements/1.1/"
        xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0">
        <office:meta>
          <dc:title>ODT Title</dc:title>
          <dc:creator>Alice</dc:creator>
          <dc:language>en</dc:language>
          <meta:keyword>alpha</meta:keyword>
        </office:meta>
      </office:document-meta>
    XML
  end

  def odt_bytes(content: content_xml, meta: meta_xml, manifest: nil, encrypted: false)
    bytes = build_zip(
      'mimetype' => 'application/vnd.oasis.opendocument.text',
      'content.xml' => content,
      'meta.xml' => meta
    )
    if manifest
      build_zip(
        'mimetype' => 'application/vnd.oasis.opendocument.text',
        'content.xml' => content,
        'meta.xml' => meta,
        'META-INF/manifest.xml' => manifest
      )
    elsif encrypted
      encrypted_zip(bytes)
    else
      bytes
    end
  end

  # Flip the general-purpose encryption bit in the local and central
  # headers of the content.xml entry.
  def encrypted_zip(bytes)
    data = bytes.dup
    offsets = []
    cursor = 0
    while (index = data.index("PK\x03\x04".b, cursor))
      offsets << index
      cursor = index + 4
    end
    offsets.each do |offset|
      fields = data[offset, 30].unpack('VvvvvvVVVvv')
      name_len = fields[9]
      fields[10]
      name = data[offset + 30, name_len].to_s
      next unless name == 'content.xml'

      flags = fields[2] | 1
      data[offset + 6, 2] = [flags].pack('v')
    end
    cursor = 0
    while (index = data.index("PK\x01\x02".b, cursor))
      fields = data[index, 46].unpack('VvvvvvvVVVvvvvvVV')
      name_len = fields[10]
      name = data[index + 46, name_len].to_s
      cursor = index + 4
      next unless name == 'content.xml'

      flags = fields[3] | 1
      data[index + 8, 2] = [flags].pack('v')
    end
    data
  end

  def deep_find(node, klass, seen = {}.compare_by_identity)
    return nil unless node.is_a?(Ceradoc::CoreModel::Base)
    return nil if seen[node]

    seen[node] = true
    return node if node.is_a?(klass)

    node.class.attributes.each_key do |name|
      value = node.public_send(name)
      items = value.is_a?(Array) ? value : [value]
      items.each do |item|
        found = deep_find(item, klass, seen)
        return found if found
      end
    end
    nil
  end

  it 'parses an ODT package into the typed ODT parsing model' do
    model = described_class.parse(odt_bytes)
    expect(model).to be_a(Ceradoc::Odt::Model::Document)
    expect(model.metadata.title).to eq('ODT Title')
    expect(model.metadata.creator).to eq('Alice')
    expect(model.metadata.language).to eq('en')
    expect(model.metadata.keywords).to eq(['alpha'])
    expect(model.styles.map(&:name)).to include('Bold', 'Italic', 'PL')

    types = model.blocks.map(&:type)
    expect(types).to include('heading', 'paragraph', 'list', 'table')
    heading = model.blocks.find { |block| block.type == 'heading' }
    expect(heading.level).to eq(1)
    expect(heading.content).to eq('Heading One')

    paragraph = model.blocks.find { |block| block.type == 'paragraph' && block.content.include?('Hello') }
    inline_types = paragraph.inlines.map(&:type)
    expect(inline_types).to include('text', 'bold', 'italic', 'link', 'footnote')
    link = paragraph.inlines.find { |inline| inline.type == 'link' }
    expect(link.target).to eq('https://example.org')

    list = model.blocks.find { |block| block.type == 'list' }
    expect(list.list_style).to eq('ordered')
    expect(list.items.map(&:content)).to eq(%w[First Second])

    table = model.blocks.find { |block| block.type == 'table' }
    expect(table.rows.map(&:header)).to eq([true, false])
    expect(table.rows.first.cells.map { |cell| cell.blocks.first.content }).to eq(%w[Name Value])

    image_paragraph = model.blocks.reverse.find do |block|
      block.type == 'paragraph' && block.inlines.any? { |inline| inline.type == 'image' }
    end
    expect(image_paragraph.inlines.first.target).to eq('Pictures/plot.png')
  end

  it 'lifts ODT through correspondence tables into CoreModel' do
    core = Ceradoc.parse(odt_bytes, format: :odt)
    expect(core).to be_a(Ceradoc::CoreModel::DocumentElement)
    expect(core.title).to eq('ODT Title')

    section = core.children.grep(Ceradoc::CoreModel::SectionElement).first
    expect(section).not_to be_nil
    expect(section.title).to eq('Heading One')
    expect(deep_find(core, Ceradoc::CoreModel::BoldElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::ItalicElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::LinkElement)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::Footnote)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::ListBlock)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::Table)).not_to be_nil
    expect(deep_find(core, Ceradoc::CoreModel::Image)).not_to be_nil

    html = Ceradoc.serialize(core, to: :html)
    expect(html).to include('Heading One')
    expect(html).to include('Alpha')
  end

  it 'parses an ODT file through format detection' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'sample.odt')
      File.binwrite(path, odt_bytes)
      expect(Ceradoc.detect_format(path)).to eq(:odt)
      core = Ceradoc.parse_file(path)
      expect(core.title).to eq('ODT Title')
    end
  end

  it 'maps CoreModel back to the typed ODT model' do
    model = described_class.parse(odt_bytes)
    core = described_class.to_core(model)
    rebuilt = described_class.from_core_model(core)
    expect(rebuilt).to be_a(Ceradoc::Odt::Model::Document)
    expect(rebuilt.metadata.title).to eq('ODT Title')
    expect(rebuilt.blocks.map(&:type)).to include('heading', 'paragraph', 'list', 'table')
    table = rebuilt.blocks.find { |block| block.type == 'table' }
    expect(table.rows.first.cells.first.blocks.first.content).to eq('Name')
  end

  it 'emits typed diagnostics for encrypted, malformed and unsupported-style input' do
    _model, encrypted = described_class.parse_with_diagnostics(odt_bytes(encrypted: true))
    expect(encrypted.map(&:code)).to include('ODT002')

    _model, malformed = described_class.parse_with_diagnostics('not a zip')
    expect(malformed.map(&:code)).to include('ODT001')

    _model, bad_xml = described_class.parse_with_diagnostics(odt_bytes(content: '<broken'))
    expect(bad_xml.map(&:code)).to include('ODT004')

    styled = content_xml(extra: '<text:span text:style-name="Missing">x</text:span>')
    _model, style_diags = described_class.parse_with_diagnostics(
      odt_bytes(content: styled)
    )
    expect(style_diags.map(&:code)).to include('ODT003')
  end

  it 'is an input-only format with no writer' do
    expect(described_class.serialize?).to be(false)
    core = described_class.to_core(described_class.parse(odt_bytes))
    expect { Ceradoc.serialize(core, to: :odt) }
      .to raise_error(Ceradoc::UnsupportedFormatError)
  end
end
