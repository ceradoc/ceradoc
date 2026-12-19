# frozen_string_literal: true

require 'spec_helper'

# Global CLAUDE.md rule #8: NEVER use `respond_to?` for type checking.
# This guard keeps it out of every gem's lib/ tree.
RSpec.describe 'no respond_to? type-dispatch in lib/' do
  it 'project Ruby code never calls respond_to?' do
    root = File.expand_path('../../..', __dir__)
    patterns = ['ceradoc*/lib/**/*.rb', 'bench/**/*.rb', 'examples/**/*.rb', 'roundtrip/lib/**/*.rb']
    files = patterns.flat_map { |pattern| Dir.glob(File.join(root, pattern)) }.uniq
    expect(files).not_to be_empty

    offenders = files.each_with_object([]) do |file, list|
      File.readlines(file).each_with_index do |line, idx|
        next if line.strip.start_with?('#')
        next unless line.match?(/\brespond_to\?/)

        list << "#{file.delete_prefix("#{root}/")}:#{idx + 1}: #{line.strip}"
      end
    end

    expect(offenders).to be_empty,
                         "respond_to? found in lib/ (use is_a? or rely on the type hierarchy):\n#{offenders.join("\n")}"
  end
end
