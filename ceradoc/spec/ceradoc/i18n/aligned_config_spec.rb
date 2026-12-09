# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ceradoc::I18n::AlignedConfig do
  it 'defaults to aligned mode' do
    expect(described_class.new.mode).to eq('aligned')
    expect(described_class.new).to be_aligned
  end

  it 'accepts the inline mode' do
    expect(described_class.new(mode: 'inline')).not_to be_aligned
  end

  it 'rejects an unknown mode' do
    expect { described_class.new(mode: 'mirrored').validate! }
      .to raise_error(ArgumentError, /mode must be one of/)
  end

  it 'requires at least two languages in aligned mode' do
    expect { described_class.new(languages: ['en']).validate! }
      .to raise_error(ArgumentError, /at least two languages/)
    expect(described_class.new(languages: %w[en ja]).validate!).to be_a(described_class)
  end

  it 'round-trips through the generated mapping' do
    config = described_class.new(mode: 'aligned', languages: %w[en ja])
    loaded = described_class.from_json(config.to_json)

    expect(loaded).to eq(config)
  end
end
