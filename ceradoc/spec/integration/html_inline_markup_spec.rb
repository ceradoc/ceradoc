# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'HTML inline markup to AsciiDoc (#372)', type: :integration do
  # The HTML Markup converter parks an inline element's subtree under
  # `nested_elements`; the AsciiDoc writer walks it so styled content
  # is never dropped on the html→asciidoc path.
  def convert(html)
    Ceradoc.convert(html, from: :html, to: :asciidoc)
  end

  it 'converts the issue repro keeping both styled spans' do
    expect(convert('<p>hello <b>world</b> and <em>soft</em></p>'))
      .to include('*world*').and include('_soft_')
  end

  it 'converts plain b content' do
    expect(convert('<p><b>bold</b></p>')).to include('*bold*')
  end

  it 'converts strong content' do
    expect(convert('<p><strong>strong</strong></p>')).to include('*strong*')
  end

  it 'converts em content' do
    expect(convert('<p><em>soft</em></p>')).to include('_soft_')
  end

  it 'converts i content' do
    expect(convert('<p>plain <i>italic</i> text</p>'))
      .to include('plain _italic_ text')
  end

  it 'converts nested b>i with italic innermost' do
    expect(convert('<p><b><i>both</i></b></p>')).to include('*_both_*')
  end

  it 'converts nested i>b with italic innermost' do
    expect(convert('<p><i><b>both</b></i></p>')).to include('*_both_*')
  end

  it 'keeps bold text nested inside a link label' do
    html = '<p>see <a href="http://example.com"><b>link</b></a> now</p>'
    expect(convert(html)).to include('see http://example.com[link] now')
  end

  it 'keeps mixed text and markup inside one styled span' do
    expect(convert('<p><b>x<i>y</i>b</b></p>')).to include('*x')
      .and include('y')
      .and include('b*')
  end

  # Canonical inline shape: the flat run text lives in `content` (every
  # lane's renderer reads it) and the structured subtree in
  # `nested_elements`. The HTML lane therefore fills both, so a styled run
  # written to Markdown keeps its text instead of rendering `****`.
  it 'carries the text in content on strong and em' do
    core = Ceradoc.parse('<p><strong>strong</strong> and <em>soft</em></p>',
                         format: :html)
    paragraph = core.children.grep(Ceradoc::CoreModel::ParagraphBlock).first
    bold = paragraph.children.grep(Ceradoc::CoreModel::BoldElement).first
    italic = paragraph.children.grep(Ceradoc::CoreModel::ItalicElement).first

    expect(bold.content).to eq('strong')
    expect(bold.nested_elements).not_to be_empty
    expect(italic.content).to eq('soft')
    expect(italic.nested_elements).not_to be_empty
  end

  it 'converts HTML strong and em to Markdown with their text' do
    expect(Ceradoc.convert('<p>hello <strong>world</strong> and <em>soft</em></p>',
                           from: :html, to: :markdown))
      .to eq('hello **world** and *soft*')
  end

  it 'converts an HTML styled span back to HTML with its text' do
    expect(Ceradoc.convert('<p><strong>world</strong></p>', from: :html, to: :html))
      .to include('<strong>world</strong>')
  end
end
