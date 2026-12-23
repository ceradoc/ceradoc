# frozen_string_literal: true

# Deprecated shim entrypoint: the Markdown namespace lives in the ceradoc gem.
require 'ceradoc'

Ceradoc.const_get(:Markdown)
