# frozen_string_literal: true

# Deprecated shim entrypoint: the Html namespace lives in the ceradoc gem.
require 'ceradoc'

Ceradoc.const_get(:Html)
