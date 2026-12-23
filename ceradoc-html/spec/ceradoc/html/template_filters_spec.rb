# frozen_string_literal: true

require 'spec_helper'
require 'liquid'

RSpec.describe Ceradoc::Html::TemplateFilters do
  # Filters register into the renderer's own Liquid environment (see
  # Ceradoc::Html::TemplateCaching), never the shared default environment,
  # so each example renders through its own environment.
  def render(template, assigns)
    environment = Liquid::Environment.new
    environment.register_filter(described_class)
    Liquid::Template.parse(template, environment: environment).render(assigns)
  end

  describe '#escape_html' do
    it 'escapes HTML special characters' do
      expect(render('{{ content | escape_html }}', 'content' => '<b>Bold</b>'))
        .to eq('&lt;b&gt;Bold&lt;/b&gt;')
    end

    it 'handles nil input' do
      expect(render('{{ content | escape_html }}', 'content' => nil)).to eq('')
    end
  end

  describe '#escape_attr' do
    it 'escapes attribute values' do
      expect(render('{{ value | escape_attr }}', 'value' => '"quoted"'))
        .to eq('&quot;quoted&quot;')
    end
  end

  describe '#safe_json' do
    it 'produces valid JSON' do
      result = render('{{ data | safe_json }}', 'data' => { 'key' => 'value' })
      parsed = JSON.parse(result)
      expect(parsed['key']).to eq('value')
    end

    it 'escapes script tags' do
      result = render('{{ data | safe_json }}', 'data' => '</script><script>alert(1)')
      expect(result).not_to include('</script>')
    end
  end

  describe '#render_element' do
    it 'returns empty string for nil' do
      expect(render('{{ content | render_element }}', 'content' => nil)).to eq('')
    end
  end
end
