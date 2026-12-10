# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/cli'
require 'tmpdir'

RSpec.describe Ceradoc::CLI do
  let(:cli) { described_class.new }

  before do
    require 'ceradoc/asciidoc'
  end

  describe '#select' do
    let(:bilingual) do
      <<~ADOC
        = Spec

        [lang=jp]
        == Content

        居住その他の目的をもって構築された建築物。

        [lang=en]
        == Content (English)

        A building constructed for residential purposes.
      ADOC
    end

    let(:file) do
      dir = Dir.mktmpdir
      path = File.join(dir, 'bilingual.adoc')
      File.write(path, bilingual)
      path
    end

    def run_select(lang)
      cli.options = { lang: lang, verbose: false }
      capture_stdout { cli.select(file) }
    end

    it 'outputs the selected language tree' do
      output = run_select('ja')

      expect(output).to include('居住その他の目的')
      expect(output).not_to include('residential')
    end

    it 'accepts the legacy jp spelling' do
      output = run_select('jp')

      expect(output).to include('居住その他の目的')
    end

    it 'outputs the base language tree for the other code' do
      output = run_select('en')

      expect(output).to include('residential')
      expect(output).not_to include('居住')
    end

    it 'writes to the output file when given' do
      Dir.mktmpdir do |dir|
        out = File.join(dir, 'selected.adoc')

        cli.options = { lang: 'ja', output: out, verbose: false }
        capture_stdout { cli.select(file) }

        expect(File.read(out)).to include('居住その他の目的')
      end
    end

    it 'serializes to the requested output format' do
      cli.options = { lang: 'ja', to: 'md', verbose: false }
      output = capture_stdout { cli.select(file) }

      expect(output).to include('# Content')
    end
  end

  # Helper to capture stdout
  def capture_stdout
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  rescue SystemExit
    $stdout.string
  ensure
    $stdout = original_stdout
  end
end
