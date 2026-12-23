# frozen_string_literal: true

# Deprecated shim entrypoint: the Docx namespace lives in the ceradoc gem.
require 'ceradoc'

Ceradoc.const_get(:Docx)
