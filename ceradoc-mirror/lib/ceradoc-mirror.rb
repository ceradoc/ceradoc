# frozen_string_literal: true

require 'ceradoc'

module Ceradoc
  module Mirror
    # autoload target: loading mirror.rb populates the Mirror namespace.
    autoload :Error, "#{__dir__}/ceradoc/mirror"
  end
end

# Side-effect: registers format modules with Ceradoc registry.
Ceradoc::Mirror.const_get(:Error)
Ceradoc::Mirror.const_get(:MirrorJsonFormat)
Ceradoc::Mirror.const_get(:MirrorYamlFormat)

# Ensure Ceradoc error classes are loaded (autoloaded via Ceradoc::Error).
Ceradoc::Error
