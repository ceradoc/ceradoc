# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/markdown'
require 'tmpdir'

RSpec.describe Ceradoc::Markdown::Lint do
  def lint(content)
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'doc.md')
      File.write(path, content)
      Ceradoc::Lint.run(path)
    end
  end

  it 'registers the markdown rules' do
    expect(Ceradoc::Lint.registry.rule_ids(:markdown))
      .to contain_exactly('MD001', 'MD024', 'MD025', 'MD040')
  end

  describe 'MD001 heading levels' do
    it 'flags skipped levels' do
      expect(lint("# T\n\n## S\n\n#### D\n").map(&:code)).to eq(%w[MD001])
    end

    it 'accepts single-step nesting' do
      expect(lint("# T\n\n## S\n\n### D\n")).to be_empty
    end
  end

  describe 'MD024 duplicate headings' do
    it 'flags same-level duplicates' do
      violations = lint("# T\n\n## S\n\ntext\n\n## S\n\nmore\n")

      expect(violations.map(&:code)).to eq(%w[MD024])
      expect(violations.first.message).to include('level 2')
    end

    it 'accepts the same text at different levels' do
      expect(lint("# S\n\n## S\n")).to be_empty
    end
  end

  describe 'MD025 single title' do
    it 'flags a second level-1 heading' do
      expect(lint("# T\n\n# U\n").map(&:code)).to eq(%w[MD025])
    end
  end

  describe 'MD040 fenced code language' do
    it 'flags a fence with no language' do
      expect(lint("```\nplain\n```\n").map(&:code)).to eq(%w[MD040])
    end
  end

  it 'reports clean documents as empty' do
    expect(lint("# T\n\n## S\n\ntext\n")).to be_empty
  end
end
