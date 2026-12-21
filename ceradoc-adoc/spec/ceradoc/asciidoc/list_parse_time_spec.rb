# frozen_string_literal: true

require 'spec_helper'

# line_not_text used the full list rules as its guard, so every
# continuation line re-parsed the rest of the list: parse time doubled with
# each item (a 20-item list took over a minute; ceradoc#308). The guard now
# looks one line deep. These run in a child process under a hard limit
# because the native parser cannot be interrupted from Ruby.
RSpec.describe 'List parse time (#308)' do
  # fork is unavailable on Windows, so the child is a fresh ruby process.
  def parsed_within?(text, seconds)
    script = "require 'bundler/setup'; require 'ceradoc'; require 'ceradoc/asciidoc'; " \
             'Ceradoc::AsciiDoc.parse($stdin.binmode.read); exit!(0)'
    reader, writer = IO.pipe
    pid = Process.spawn(RbConfig.ruby, '-I', File.expand_path('../../../lib', __dir__),
                        '-e', script, in: reader)
    reader.close
    writer.binmode.write(text)
    writer.close
    exited_successfully_within?(pid, seconds)
  end

  def exited_successfully_within?(pid, seconds)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      _, status = Process.wait2(pid, Process::WNOHANG)
      return status.success? if status

      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        Process.kill('KILL', pid)
        Process.wait(pid)
        return false
      end
      sleep 0.05
    end
  end

  {
    'unordered' => ->(i) { "* item #{i}" },
    'ordered' => ->(i) { ". item #{i}" },
    'definition' => ->(i) { "term#{i}:: definition #{i}" },
    'term-only definition' => ->(i) { "term#{i}::" }
  }.each do |kind, line|
    it "parses a 60-item #{kind} list in bounded time" do
      text = "intro\n\n#{(1..60).map { |i| line.call(i) }.join("\n")}\n"
      expect(parsed_within?(text, 20)).to be(true)
    end
  end

  it 'parses a definition list inside an example block in bounded time' do
    items = (1..60).map { |i| "requirement:: /req/gm/#{i}" }.join("\n")
    expect(parsed_within?("====\n[%metadata]\n#{items}\n====\n", 20)).to be(true)
  end

  it 'still stops a definition body at the next definition' do
    doc = Ceradoc::AsciiDoc.parse("a:: one\nb:: two\n")
    list = doc.sections.first
    expect(list).to be_a(Ceradoc::AsciiDoc::Model::List::Definition)
    expect(list.items.size).to eq(2)
  end
end
