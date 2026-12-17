# frozen_string_literal: true

require 'simplecov'
SimpleCov.start do
  add_filter '/spec/'
  add_filter '/bin/'
end

require 'bundler/setup'
require 'ceradoc'
require 'ceradoc/markdown'

# parsanol-ruby#570: after a markdown parse, the NEXT markdown parse in
# the process loses captures (truncated text at typographic/entity
# boundaries) — the bound-vs-legacy differential parses each fixture
# twice, so it must skip under live pollution. Lifts with the engine fix.
def ceradoc_markdown_parse_pollution?
  @ceradoc_markdown_parse_pollution ||= begin
    fixture = File.join(__dir__, 'fixtures/kramdown/block/04_header/with_header_links.text')
    src = File.exist?(fixture) ? File.read(fixture) : "## H {#h} -1- here\n"
    first = Ceradoc::Markdown.parse(src).to_json
    second = Ceradoc::Markdown.parse(src).to_json
    first != second
  end
end

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching :focus
  config.example_status_persistence_file_path = 'spec/examples.txt'
  config.disable_monkey_patching!
  config.warnings = true
  config.order = :random
  Kernel.srand config.seed
end

# Define the markdown_example helper for parser specs
module MarkdownExampleHelper
  # Helper to convert Parsanol::Slice objects to plain strings
  # This is a module_function so it can be called from within it blocks

  module_function

  def convert_slices_to_strings(obj)
    case obj
    when Parsanol::Slice
      obj.to_s
    when Hash
      obj.transform_values { |v| convert_slices_to_strings(v) }
    when Array
      obj.map { |v| convert_slices_to_strings(v) }
    else
      obj
    end
  end

  def markdown_example(number, markdown, expected_ast, strip: true)
    it "parses example #{number}" do
      content = strip ? "#{markdown.strip}\n" : markdown
      result = described_class.new.parse(content)
      # Apply post-processing (escape sequences, etc.)
      processor = Ceradoc::Markdown::Parser::AstProcessor
      processed = processor.process(result)
      # Convert any remaining Parsanol::Slice to strings for comparison
      # Use the module_function directly since we're inside an it block
      result = MarkdownExampleHelper.convert_slices_to_strings(processed)
      expect(result).to eq(expected_ast)
    end
  end
end

RSpec.configure do |config|
  config.extend MarkdownExampleHelper
end

module Ceradoc
  module Markdown
    module SpecSupport
      DSL_DIR = File.expand_path('support/markdown_dsl', __dir__)
      autoload :AttributeLists, "#{DSL_DIR}/attribute_lists"
      autoload :ParsanolAtoms, "#{DSL_DIR}/parsanol_atoms"
      autoload :BlockParser, "#{DSL_DIR}/block_parser"
      autoload :InlineParser, "#{DSL_DIR}/inline_parser"
      autoload :MetanormaInlineParser, "#{DSL_DIR}/metanorma_inline_parser"
    end
  end
end
