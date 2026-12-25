# frozen_string_literal: true

require 'spec_helper'
require 'ceradoc'

# A platform gem ships one binary per Ruby ABI at
# lib/ceradoc/<major.minor>/ceradoc_native.<dlext>, and the loader prefers
# the running Ruby's own binary. Some of those binaries load and then abort
# the VM on first use (see Ceradoc::Native::UNSAFE_VERSIONED_EXTENSIONS), so
# the loader has to exclude them by name before ever issuing the `require`.
RSpec.describe Ceradoc::Native do
  describe '.abi_version' do
    it 'is the major.minor pair the platform gems key binaries by' do
      expect(described_class.abi_version).to eq(RUBY_VERSION.split('.').take(2).join('.'))
    end
  end

  describe '.unsafe_versioned_extension?' do
    it 'excludes the shipped 4.1 binary on darwin' do
      expect(described_class.unsafe_versioned_extension?('4.1', 'darwin23')).to be(true)
      expect(described_class.unsafe_versioned_extension?('4.1', 'darwin24')).to be(true)
    end

    it 'keeps every other ABI loadable on darwin' do
      %w[3.3 3.4 4.0].each do |abi|
        expect(described_class.unsafe_versioned_extension?(abi, 'darwin23')).to be(false)
      end
    end

    it 'keeps the 4.1 binary loadable where the shim is linked' do
      %w[x86_64-linux-gnu aarch64-linux-gnu mingw32-ucrt].each do |host_os|
        expect(described_class.unsafe_versioned_extension?('4.1', host_os)).to be(false)
      end
    end

    it 'defaults its arguments to the running Ruby and host' do
      expected = described_class.unsafe_versioned_extension?(described_class.abi_version,
                                                             RbConfig::CONFIG['host_os'])

      expect(described_class.unsafe_versioned_extension?).to eq(expected)
    end
  end

  describe '.extension_candidates' do
    it 'puts the per-ABI binary first, then the rake-compile and in-tree paths' do
      expect(described_class.extension_candidates('4.1', 'x86_64-linux-gnu')).to eq(
        ['ceradoc/4.1/ceradoc_native', 'ceradoc/ceradoc_native', described_class::EXTENSION_PATH]
      )
    end

    it 'drops the per-ABI binary, and only that one, where it is unsafe' do
      expect(described_class.extension_candidates('4.1', 'darwin23')).to eq(
        ['ceradoc/ceradoc_native', described_class::EXTENSION_PATH]
      )
    end

    it 'never offers an unsafe per-ABI binary, whatever the Ruby reports' do
      candidates = described_class.extension_candidates('4.1', 'darwin23')

      expect(candidates).not_to include(a_string_matching(%r{ceradoc/4\.1/}))
    end
  end

  describe 'UNSAFE_VERSIONED_EXTENSIONS' do
    it 'is frozen, so the exclusion list cannot grow at run time' do
      expect(described_class::UNSAFE_VERSIONED_EXTENSIONS).to be_frozen
    end

    it 'only excludes binaries for ABIs the gem actually ships' do
      shipped = %w[3.3 3.4 4.0 4.1]

      described_class::UNSAFE_VERSIONED_EXTENSIONS.each_value do |versions|
        expect(shipped).to include(*versions)
      end
    end
  end
end
