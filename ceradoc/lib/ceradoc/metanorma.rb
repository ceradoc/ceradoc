# frozen_string_literal: true

# Optional output integration. Generic Ceradoc users do not load the SDK.
require 'metanorma/document'
require 'metanorma/standoc/document'

module Ceradoc
  module Metanorma
    autoload :Builder, "#{__dir__}/metanorma/builder"
    autoload :IsoBuilder, "#{__dir__}/metanorma/iso_builder"
  end
end

# Trigger autoload so Builder and its UnsupportedNode are defined.
Ceradoc::Metanorma.const_get(:Builder)
