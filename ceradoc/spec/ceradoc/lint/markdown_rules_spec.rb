# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe 'Markdown lint rules' do
  def lint(text, name = 'doc.md')
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      Ceradoc::Lint.run(path, format: :markdown)
    end
  end

  it 'declares its rule set to the Context lint registry' do
    expect(Ceradoc::Lint.registry.rule_ids(:markdown))
      .to contain_exactly('MD001', 'MD024', 'MD025', 'MD040')
  end

  describe Ceradoc::Markdown::Lint::DocumentTitle do
    it 'reports a second level-1 heading' do
      diagnostics = lint("# A\n\n## B\n\n# C\n")

      expect(diagnostics.map(&:code)).to eq(%w[MD025])
      expect(diagnostics.first.message).to include('multiple top-level headings')
    end

    it 'accepts one level-1 heading above deeper ones' do
      expect(lint("# A\n\n## B\n\n### C\n")).to be_empty
    end

    it 'is a warning: the document renders with an ambiguous outline' do
      expect(lint("# A\n\n# C\n").map(&:severity)).to eq(%w[warning])
    end
  end

  describe Ceradoc::Markdown::Lint::CodeLanguage do
    it 'reports a fenced code block with no language' do
      diagnostics = lint("```\nplain\n```\n")

      expect(diagnostics.map(&:code)).to eq(%w[MD040])
      expect(diagnostics.first.message).to eq('fenced code block has no language')
    end

    it 'accepts a fenced block that names one' do
      expect(lint("```ruby\nputs 1\n```\n")).to be_empty
    end
  end
end
