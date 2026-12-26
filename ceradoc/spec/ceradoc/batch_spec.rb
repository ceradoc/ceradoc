# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

# Worker Ractors exist on CRuby everywhere except Windows (the Ractor
# conformance spec skips Windows too); everywhere else a batch runs on
# the caller Ractor and still has to produce the same results.
PARALLEL_RACTORS = RUBY_ENGINE == 'ruby' && defined?(Ractor) &&
                   !/mingw|mswin|windows/.match?(Gem::Platform.local.os)

# Batch conversion (#674): one Result per input, in input order, whether
# worker Ractors converted the corpus or the caller did it alone; a
# failing input is data, never an exception out of the batch.
RSpec.describe Ceradoc::Batch do
  let(:context) { Ceradoc::Context.new }
  let(:batch) { described_class.new(context: context, workers: 4) }
  let(:documents) { Array.new(1000) { |i| "= Document #{i}\n\nHello *world* #{i}.\n\n* a\n* b\n" } }
  let(:inputs) { documents.map { |text| Ceradoc::Batch::Input.new(text: text) } }
  let(:sequential_batch) { described_class.new(context: context, workers: 4) }

  def sequential_outputs(batch_inputs, from: :asciidoc, to: :markdown)
    sequential_batch.convert_all(batch_inputs, from: from, to: to, main_ractor_only: [from])
  end

  describe Ceradoc::Batch::Input do
    it 'requires exactly one of path or text' do
      expect { described_class.new }.to raise_error(ArgumentError, /path or text/)
      expect { described_class.new(path: 'a.adoc', text: '= T') }.to raise_error(ArgumentError, /path or text/)
    end

    it 'is a frozen value object with deep-frozen options' do
      options = { toc: true, title: 'Titles' }
      input = described_class.new(path: 'a.adoc'.dup, format: 'adoc', options: options)

      expect(input).to be_frozen
      expect(input.format).to eq(:adoc)
      expect(input.options).to eq(toc: true, title: 'Titles')
      expect(input.options).to be_frozen
      expect(input.anchor).to eq('a.adoc')
      expect(Ractor.shareable?(input)).to be(true) if defined?(Ractor)
    end

    it 'anchors a text input by its first line' do
      expect(described_class.new(text: "# Title\n\nbody").anchor).to eq('# Title')
    end

    it 'coerces paths and manifest entries' do
      paths = described_class.coerce('docs/a.md')
      entry = described_class.coerce('text' => "# T\n", 'format' => 'markdown')

      expect(paths.path).to eq('docs/a.md')
      expect(entry.text).to eq("# T\n")
      expect(entry.format).to eq(:markdown)
      expect { described_class.coerce(42) }.to raise_error(ArgumentError)
    end
  end

  describe Ceradoc::Batch::Result do
    let(:input) { Ceradoc::Batch::Input.new(text: "= T\n") }

    it 'records the output and duration of a successful conversion' do
      result = described_class.record(input) { "= T\n" }

      expect(result).to be_frozen
      expect(result).to be_ok
      expect(result.output).to eq("= T\n")
      expect(result.error).to be_nil
      expect(result.diagnostics).to be_empty
      expect(result.duration).to be >= 0
    end

    it 'records a raised error as data with an error diagnostic' do
      result = described_class.record(input) { raise Ceradoc::Error, 'boom' }

      expect(result).not_to be_ok
      expect(result.output).to be_nil
      expect(result.error).to eq('Ceradoc::Error: boom')
      expect(result.diagnostics.map(&:code)).to eq(['BATCH001'])
      expect(result.diagnostics.first.severity).to eq('error')
      expect(result.diagnostics.first.message).to eq('boom')
    end
  end

  describe '#convert_all' do
    it 'converts 1,000 documents in input order, byte-identical to the sequential run' do
      parallel = batch.convert_all(inputs, from: :asciidoc, to: :markdown)
      sequential = sequential_batch.convert_all(inputs, from: :asciidoc, to: :markdown,
                                                        main_ractor_only: [:asciidoc])

      expect(parallel.size).to eq(1000)
      expect(parallel.map(&:input)).to eq(inputs)
      expect(parallel.map(&:output)).to eq(sequential.map(&:output))
      expect(parallel.map(&:ok?)).to all(be(true))
      expect(sequential.map(&:ok?)).to all(be(true))
      expect(sequential_batch.execution).to eq(:sequential)
      expect(batch.execution).to eq(PARALLEL_RACTORS ? :parallel : :sequential)
      expect(parallel.first.output).to start_with('# Document 0')
      expect(parallel.last.output).to start_with('# Document 999')
    end

    it 'turns a failing input into a Result while the rest succeed' do
      mixed = inputs.first(9) << Ceradoc::Batch::Input.new(text: "# T\n", format: :nosuchformat)
      mixed << Ceradoc::Batch::Input.new(path: '/nonexistent/document.adoc')

      results = batch.convert_all(mixed, from: :asciidoc, to: :markdown)

      expect(results.size).to eq(11)
      expect(results.first(9).map(&:ok?)).to all(be(true))
      expect(results.first(9).map(&:output)).to eq(sequential_outputs(mixed.first(9)).map(&:output))
      expect(results[9]).not_to be_ok
      expect(results[9].error).to include('nosuchformat')
      expect(results[9].diagnostics.map(&:severity)).to eq(['error'])
      expect(results[10].error).to include('File not found')
      expect(results[10].input.path).to eq('/nonexistent/document.adoc')
    end

    it 'keeps results in input order whatever order they complete in' do
      # Sizes differ 20x, so a worker finishes the short ones long before the long ones.
      varied = inputs.first(50).each_with_index.map do |input, index|
        Ceradoc::Batch::Input.new(text: input.text + ("paragraph\n\n" * (index * 20)))
      end

      results = batch.convert_all(varied, from: :asciidoc, to: :markdown)

      expect(results.map(&:output)).to eq(sequential_outputs(varied).map(&:output))
      expect(results.map(&:input)).to eq(varied)
    end

    it 'reads path inputs and detects their format when no source format is given' do
      Dir.mktmpdir('ceradoc_batch_spec') do |dir|
        paths = inputs.first(5).each_with_index.map do |input, index|
          File.write(path = File.join(dir, "doc-#{index}.adoc"), input.text)
          path
        end

        results = batch.convert_all(paths, from: nil, to: :markdown)

        expect(results.map(&:ok?)).to all(be(true))
        expect(results.map(&:output)).to eq(sequential_outputs(inputs.first(5)).map(&:output))
      end
    end

    it 'lets an input override the batch source format and options' do
      markdown = Ceradoc::Batch::Input.new(text: "# Title\n\nHello.\n", format: :markdown)

      results = batch.convert_all([markdown], from: :asciidoc, to: :html,
                                              main_ractor_only: [:html], toc: true)

      expect(results.first).to be_ok
      expect(results.first.output).to include('Hello')
    end

    describe 'main-Ractor-only inputs' do
      it 'runs excluded inputs on the caller Ractor with identical output' do
        results = batch.convert_all(inputs.first(20), from: :asciidoc, to: :markdown,
                                                      main_ractor_only: [:asciidoc])

        expect(batch.execution).to eq(:sequential)
        expect(results.map(&:ok?)).to all(be(true))
        expect(results.map(&:output)).to eq(sequential_outputs(inputs.first(20)).map(&:output))
      end

      it 'matches rules against the target format, so HTML renders on the caller by default' do
        results = batch.convert_all(inputs.first(3), from: :asciidoc, to: :html)

        expect(batch.execution).to eq(:sequential)
        expect(results.map(&:ok?)).to all(be(true))
        expect(results.first.output).to include('<')
      end

      it 'fails HTML in a worker with the Liquid contract error, as data' do
        results = batch.convert_all(inputs.first(3), from: :asciidoc, to: :html, main_ractor_only: [])

        if PARALLEL_RACTORS
          expect(results.map(&:ok?)).to all(be(false))
          expect(results.first.error).to include('Liquid')
          expect(results.first.diagnostics.map(&:severity)).to all(eq('error'))
        else
          # No worker Ractors: the exclusion list alone decides where an input runs.
          expect(batch.execution).to eq(:sequential)
          expect(results.map(&:ok?)).to all(be(true))
        end
      end

      it 'accepts a Proc rule over the input and target format' do
        rule = ->(input, to) { to == :markdown && input.text.include?('Document 3') }
        results = batch.convert_all(inputs.first(10), from: :asciidoc, to: :markdown,
                                                      main_ractor_only: [rule])

        expect(results.map(&:ok?)).to all(be(true))
        expect(results.map(&:output)).to eq(sequential_outputs(inputs.first(10)).map(&:output))
      end
    end

    describe 'sequential fallback' do
      it 'runs on the caller Ractor with a single worker' do
        single = described_class.new(context: context, workers: 1)
        results = single.convert_all(inputs.first(20), from: :asciidoc, to: :markdown)

        expect(single.workers).to eq(1)
        expect(single.execution).to eq(:sequential)
        expect(results.map(&:ok?)).to all(be(true))
        expect(results.map(&:output)).to eq(sequential_outputs(inputs.first(20)).map(&:output))
      end

      it 'uses the caller Context — hooks included — when hooks cannot reach a worker' do
        context.hooks.register(:before_parse) { |content, **| content.sub('Hello', 'Hooked') }

        results = batch.convert_all(inputs.first(10), from: :asciidoc, to: :markdown)

        expect(batch.execution).to eq(:sequential)
        expect(results.map(&:ok?)).to all(be(true))
        expect(results.first.output).to include('Hooked **world**')
        expect(results.first.output).to include('# Document 0')
        expect(results.first.output).not_to include('Hello')
      end

      it 'keeps an input whose options a Ractor cannot receive on the caller Ractor' do
        unshareable = Array.new(2) do |i|
          Ceradoc::Batch::Input.new(text: "= T #{i}\n\nHello.\n", options: { handler: proc {} })
        end
        mixed = inputs.first(8) + unshareable

        results = batch.convert_all(mixed, from: :asciidoc, to: :markdown)

        expect(results.map(&:ok?)).to all(be(true))
        expect(results.map(&:output)).to eq(sequential_outputs(mixed).map(&:output))
      end
    end
  end
end
