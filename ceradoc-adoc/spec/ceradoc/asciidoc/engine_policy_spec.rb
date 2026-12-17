# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'AsciiDoc engine policy' do
  it 'parses on the native engine by default' do
    parser = Ceradoc::AsciiDoc::Parser::Base.new
    # The runtime parser is the PARG artifact (native by default); the
    # Ruby engine stays available via mode: :ruby and remains the parity
    # reference (engine_differential_spec, incl. tables).
    tree = parser.parse('== H')
    expect(tree).to include(:document)
  end

  it 'still reaches the Ruby engine when requested' do
    parser = Ceradoc::AsciiDoc::Parser::Base.new
    tree = parser.parse('== H', mode: :ruby)
    expect(tree).to include(:document)
  end
end
