# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc/cli'
require 'fileutils'
require 'tmpdir'
require 'stringio'
require 'ceradoc/latex'
require 'ceradoc/rst'
require 'ceradoc/selagraph'

RSpec.describe Ceradoc::CLI do
  let(:cli) { described_class.new }
  let(:temp_dir) { Dir.mktmpdir('ceradoc_cli_fmt_spec') }

  before { require 'ceradoc/markdown' }

  after do
    FileUtils.remove_entry(temp_dir) if File.directory?(temp_dir)
  end

  def write(name, text)
    path = File.join(temp_dir, name)
    File.write(path, text)
    path
  end

  # Captures stdout and the exit status (nil when the command returned
  # normally) — SystemExit must not escape into RSpec.
  def capture_stdout_with_exit
    original_stdout = $stdout
    $stdout = StringIO.new
    status = nil
    yield
    [$stdout.string, status]
  rescue SystemExit => e
    [$stdout.string, e.status]
  ensure
    $stdout = original_stdout
  end

  describe '#fmt' do
    it 'writes the canonical text of every file to stdout' do
      path = write('doc.md', "#   T\n\n\n\n\npara\n")

      output, status = capture_stdout_with_exit do
        cli.options = {}
        cli.fmt(path)
      end

      expect(status).to be_nil
      expect(output).to eq("# T\n\npara\n")
    end

    it 'formats several files of several formats in one run' do
      md = write('a.md', "# T\n\n\n\n\npara\n")
      tex = write('b.tex', "\\begin{document}\n\n\n\na\n\n\\end{document}\n")
      rst = write('c.rst', "Title\n===\n\n\n\n\npara\n")

      output, = capture_stdout_with_exit do
        cli.options = {}
        cli.fmt(md, tex, rst)
      end

      expect(output.scan(/^$/).length).to be_positive
      expect(output).to include("# T\n\npara\n")
      expect(output).to include("Title\n=====\n\npara\n")
    end

    it 'rewrites in place with --write' do
      path = write('doc.md', "# T\n\n\n\n\npara\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { write: true }
        cli.fmt(path)
      end

      expect(status).to be_nil
      expect(File.read(path)).to eq("# T\n\npara\n")
    end

    it 'exits zero under --check when every file is canonical' do
      path = write('doc.md', "# T\n\npara\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { check: true }
        cli.fmt(path)
      end

      expect(status).to be_nil
    end

    it 'exits nonzero under --check without rewriting' do
      path = write('doc.md', "# T\n\n\n\n\npara\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { check: true }
        cli.fmt(path)
      end

      expect(status).to eq(1)
      expect(File.read(path)).to eq("# T\n\n\n\n\npara\n")
    end

    it 'names the offending file under --check' do
      path = write('doc.md', "# T\n\n\n\n\npara\n")

      expect do
        capture_stdout_with_exit do
          cli.options = { check: true }
          cli.fmt(path)
        end
      end.to output(/doc\.md is not canonically formatted/).to_stderr
    end

    it 'refuses --check together with --write' do
      path = write('doc.md', "# T\n\npara\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { check: true, write: true }
        cli.fmt(path)
      end

      expect(status).to eq(1)
    end

    it 'takes the format from --format when the extension says nothing' do
      path = write('doc.txt', "Title\n===\n\n\n\n\npara\n")

      output, = capture_stdout_with_exit do
        cli.options = { format: 'rst' }
        cli.fmt(path)
      end

      expect(output).to eq("Title\n=====\n\npara\n")
    end

    it 'reports a missing file instead of raising' do
      _output, status = capture_stdout_with_exit do
        cli.options = {}
        cli.fmt(File.join(temp_dir, 'nope.md'))
      end

      expect(status).to eq(1)
    end

    it 'filters stdin to stdout' do
      original_stdin = $stdin
      $stdin = StringIO.new("# T\n\n\n\n\npara\n")
      output, status = capture_stdout_with_exit do
        cli.options = { format: 'markdown' }
        cli.fmt
      end
      $stdin = original_stdin

      expect(status).to be_nil
      expect(output).to eq("# T\n\npara\n")
    end

    it 'requires --format for stdin, there being no extension' do
      original_stdin = $stdin
      $stdin = StringIO.new("x\n")
      _output, status = capture_stdout_with_exit do
        cli.options = {}
        cli.fmt
      end
      $stdin = original_stdin

      expect(status).to eq(1)
    end
  end

  describe '#lint across the formatter formats' do
    it 'lints each format by extension and exits nonzero on an error finding' do
      path = write('bad.tex', "\\begin{document}\n\\begin{figure}\n\\begin{figure}\n\\caption{x}\n\\end{figure}\n\\end{figure}\n\\end{document}\n")

      output, status = capture_stdout_with_exit do
        cli.options = { format: 'text' }
        cli.lint(path)
      end

      expect(status).to eq(1)
      expect(output).to include('[LATEX003]')
    end

    it 'does not fail on a warning-severity finding under --fail_on error' do
      path = write('warn.tex', "\\begin{document}\n\n\\section{A}\n\nSee \\ref{sec:gone}.\n\n\\end{document}\n")

      output, status = capture_stdout_with_exit do
        cli.options = { format: 'text', fail_on: 'error' }
        cli.lint(path)
      end

      expect(status).to be_nil
      expect(output).to include('[LATEX001]')
      expect(output).to include('No lint findings at this severity')
    end

    it 'fails on an error-severity finding under --fail_on error' do
      path = write('err.tex', "\\begin{document}\n\\begin{figure}\n\\begin{figure}\n\\caption{x}\n\\end{figure}\n\\end{figure}\n\\end{document}\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { format: 'text', fail_on: 'error' }
        cli.lint(path)
      end

      expect(status).to eq(1)
    end

    it 'rejects an unknown --fail_on severity' do
      path = write('ok2.sel', "~~ Doc\nuse iso-standard\n\n== A section\n\nhello\n")

      _output, status = capture_stdout_with_exit do
        cli.options = { format: 'text', fail_on: 'catastrophic' }
        cli.lint(path)
      end

      expect(status).to eq(1)
    end

    it 'exits zero when a Selagraph document resolves' do
      path = write('ok.sel', "~~ Doc\nuse iso-standard\n\n== A section\n\nhello\n")

      output, status = capture_stdout_with_exit do
        cli.options = { format: 'text' }
        cli.lint(path)
      end

      expect(status).to be_nil
      expect(output).to include('No lint findings')
    end
  end
end
