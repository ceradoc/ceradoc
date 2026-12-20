# frozen_string_literal: true

# Builds the Rust Ruby extension for the ceradoc gem through rb-sys/mkmf.
#
# The precompiled platform gems carry the compiled extension, so this
# script only runs for a source-gem install. It must never make an install
# fail for lack of a Rust toolchain (users reported native gems being
# uninstallable for that reason): when cargo is missing, or a non-CRuby
# engine asks, emit a no-op Makefile and let the pure-Ruby/Fiddle lane run.
def ceradoc_cargo_available?
  cargo = ENV.fetch('CARGO', 'cargo')
  system(cargo, '--version', out: File::NULL, err: File::NULL)
end

if ENV['CERADOC_PURE_RUBY'] == '1' || ENV['CERADOC_NATIVE'] == '0' ||
   RUBY_ENGINE != 'ruby' || !ceradoc_cargo_available?
  File.write('Makefile', <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn 'ceradoc: skipping the Rust extension build ' \
       "(#{RUBY_ENGINE}, cargo #{ceradoc_cargo_available? ? 'present' : 'missing'}) " \
       '— the pure-Ruby/Fiddle engine lane will be used'
  exit 0
end

require 'mkmf'
require 'rb_sys/mkmf'

create_rust_makefile('ceradoc/native/ceradoc_native') do |r|
  r.profile = ENV.fetch('RB_SYS_CARGO_PROFILE', 'release').to_sym

  # Persist RubyInstaller's headers into Make's later Cargo subprocess.
  if RUBY_PLATFORM.include?('mingw') && ENV.key?('RI_DEVKIT') && ENV.key?('MSYSTEM_PREFIX')
    sysroot = ENV.fetch('RI_DEVKIT').tr('\\', '/') + ENV.fetch('MSYSTEM_PREFIX')
    r.env['BINDGEN_EXTRA_CLANG_ARGS'] = ENV.fetch('BINDGEN_EXTRA_CLANG_ARGS') do
      "--target=x86_64-pc-windows-gnu --sysroot=#{sysroot} " \
        '-D__AVX512VLFP16INTRIN_H -D__AVX512FP16INTRIN_H'
    end
  end

  # Enable the stable-API compiled fallback for ruby-head and newer Ruby
  # majors than rb-sys's bound headers.
  r.use_stable_api_compiled_fallback = true
  r.force_install_rust_toolchain = false
end
