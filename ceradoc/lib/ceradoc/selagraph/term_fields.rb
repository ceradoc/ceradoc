# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # The canonical field lines of a Selagraph term.
    #
    # A term has two source spellings — the `iso-standard.term(...)`
    # constructor and the `~~~` field form — and the model carries their
    # fields in different raw shapes (constructor argument names, `def:`
    # versus `definition=`, bracketed `alt` values). The serializer and the
    # hub both use this one canonical list, so either spelling writes the
    # same field lines and re-reads to the same typed attributes.
    class TermFields
      # Field names the model maps to typed attributes, including the
      # constructor's argument spellings that map to the same attributes.
      # Every other field line (`iso.source:` in the corpus) is carried
      # through as an extra field.
      KNOWN = %w[r anchor term alt deprecated domain def definition example language source].freeze

      class << self
        # @param term [Model::Term] the typed term
        # @return [Array<Array(String, String)>] field name/value pairs in
        #   the order the serializer writes them
        def of(term)
          fields = []
          add = lambda do |name, value|
            fields << [name, value] unless value.nil? || value.to_s.empty?
          end
          add.call('r', term.anchor)
          add.call('alt', Array(term.alternatives).join(', '))
          add.call('deprecated', term.deprecated)
          add.call('domain', term.domain)
          add.call('def', term.definition)
          add.call('example', term.example)
          add.call('language', term.language)
          add.call('source', term.source)
          fields.concat(extras(term))
          fields
        end

        # Field lines the model does not have a typed slot for. The reserved
        # block-attribute channel is restored as `[...]` lines, not as a
        # term field.
        def extras(term)
          return [] unless term.attribute_exist?(:fields)

          extra = Array(term.fields).reject do |field|
            field.name == BLOCK_ATTRIBUTE_KEY || KNOWN.include?(field.name)
          end
          extra.map { |field| [field.name, field.value] }
        end
      end
    end
  end
end
