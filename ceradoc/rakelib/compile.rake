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
    info = RbSys::ToolchainInfo::DATA.fetch(plat) do
      { 'rust-target' => { 'arm-linux-musl' => 'arm-unknown-linux-musleabihf' }.fetch(plat) }
    end
    triple = info.fetch('rust-target')

    # ceradoc-rs depends on yeptris with `vendored` (libyeptris built by
    # the cc crate), so the child cargo build needs the cross C compiler
    # the rb-sys-dock image provides for this platform. Two toolchain-table
    # names are stale against the current images: x86_64-linux builds on
    # the host gcc (no override), and x64-mingw-ucrt uses the
    # x86_64-w64-mingw32-gcc the image's mkmf finds.
    cc = case plat
         when 'x86_64-linux' then nil
         when 'x64-mingw-ucrt' then 'x86_64-w64-mingw32-gcc'
         else info.dig('rake-compiler-dock', 'cc')
         end
    env = {}
    if cc
      env["CC_#{triple.tr('-', '_')}"] = cc
      env['TARGET_CC'] = cc
    end

    sh env, 'cargo', 'build', '--release', '-p', 'ceradoc-rs', '--target', triple
    art = Dir["target/#{triple}/release/libceradoc_rs.{so,dylib}",
              "target/#{triple}/release/ceradoc_rs.dll"].first
    raise "cdylib artifact not found for #{plat} (#{triple})" unless art

    cp art, 'lib/ceradoc/native/'
    spec.files << "lib/ceradoc/native/#{File.basename(art)}"
  end
end
