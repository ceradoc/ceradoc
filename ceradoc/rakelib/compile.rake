# frozen_string_literal: true

require 'rb_sys/extensiontask'
require 'rb_sys/toolchain_info'

gemspec = Gem::Specification.load('ceradoc.gemspec')

RbSys::ExtensionTask.new('ceradoc_native', gemspec) do |ext|
  ext.lib_dir = 'lib/ceradoc'

  # Vendor the portable C ABI cdylib into platform gems (the Fiddle/FFI
  # fallback tier): the ruby (source) gem stays binary-free; each
  # cross-gem carries its own target's libceradoc_rs next to the
  # extension. Mirrors parsanol-ruby's rakelib/compile.rake: derive the
  # Rust triple from rb_sys's own platform table and declare the file.
  ext.cross_compiling do |spec|
    next if spec.platform == Gem::Platform::RUBY

    plat = spec.platform.to_s
    triple = begin
      RbSys::ToolchainInfo::DATA.fetch(plat).fetch('rust-target')
    rescue KeyError
      { 'arm-linux-musl' => 'arm-unknown-linux-musleabihf' }.fetch(plat)
    end

    sh 'cargo', 'build', '--release', '-p', 'ceradoc-rs', '--target', triple
    art = Dir["target/#{triple}/release/libceradoc_rs.{so,dylib}",
              "target/#{triple}/release/ceradoc_rs.dll"].first
    raise "cdylib artifact not found for #{plat} (#{triple})" unless art

    cp art, 'lib/ceradoc/native/'
    spec.files << "lib/ceradoc/native/#{File.basename(art)}"
  end
end
