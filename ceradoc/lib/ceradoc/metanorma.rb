# frozen_string_literal: true

# Optional output integration. Generic Ceradoc users do not load the SDK.
require 'metanorma/document'
require 'metanorma/standoc/document'

module Ceradoc
  # Core constants needed when this optional file is required directly
  # (builder_spec runs with --options /dev/null, without spec_helper).
  autoload :CoreModel, "#{__dir__}/core_model"
  autoload :Error, "#{__dir__}/errors"
  autoload :Logger, "#{__dir__}/logger"
  autoload :Reference, "#{__dir__}/reference"
  autoload :AsciiDoc, "#{__dir__}/asciidoc"
  autoload :Markdown, "#{__dir__}/markdown"

  module Metanorma
    autoload :Builder, "#{__dir__}/metanorma/builder"
    autoload :IsoBuilder, "#{__dir__}/metanorma/iso_builder"
  end
end

# Trigger autoload so Builder and its UnsupportedNode are defined.
Ceradoc::Metanorma.const_get(:Builder)
