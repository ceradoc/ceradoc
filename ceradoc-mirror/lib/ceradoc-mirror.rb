# frozen_string_literal: true

# Deprecated shim entrypoint: the mirror namespace lives in the ceradoc gem.
require 'ceradoc'

Ceradoc.const_get(:Mirror)
Ceradoc::Mirror.const_get(:MirrorJsonFormat)
Ceradoc::Mirror.const_get(:MirrorYamlFormat)
Ceradoc::Error
