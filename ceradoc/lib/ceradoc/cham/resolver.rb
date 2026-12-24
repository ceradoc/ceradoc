# frozen_string_literal: true

module Ceradoc
  module Cham
    # Explicit resolution pass for CHAM book inheritance, subordinate
    # layers, multi-part assembly, lexicons and registry references.
    #
    # The pass performs no file I/O and never mutates the input document:
    # every caller-supplied part/lexicon/registry is a typed model, and
    # the result is a new typed document with resolved configuration and
    # annotation parameters.
    class Resolver
      INHERITED_FRONTMATTER = %i[
        title title_en genre date source hierarchy contributors dynasty era
        era_code era_year iso nature group role
      ].freeze

      def self.resolve(document, parts: [], pieces: [], lexicons: [], registries: [], book: nil)
        new(parts: parts, pieces: pieces, lexicons: lexicons, registries: registries,
            book: book).resolve(document)
      end

      def initialize(parts: [], pieces: [], lexicons: [], registries: [], book: nil)
        @parts = Array(parts)
        @pieces = Array(pieces)
        @lexicons = Array(lexicons)
        @registries = Array(registries)
        @book = book
      end

      def resolve(document)
        resolved = inherit_base(document)
        resolved = assign_configuration(resolved)
        resolved.layers = merged_layers(resolved)
        resolved.parts = merged_parts(resolved)
        resolved.lexicons = merged_lexicons(resolved)
        resolved.registries = merged_registries(resolved)
        resolve_references(resolved)
      end

      private

      def inherit_base(document)
        meta = document.frontmatter
        return document unless meta&.type == 'secondary' && !meta.base.to_s.empty?

        base = base_document(meta.base, document)
        return document unless base

        copy = document.dup
        copy.frontmatter = merged_frontmatter(base.frontmatter, meta)
        copy.book ||= base.book
        copy
      end

      def base_document(base_id, document)
        candidates = @pieces + @parts + Array(document.parts)
        candidates.find do |candidate|
          candidate_meta = candidate.frontmatter
          next false unless candidate_meta

          candidate_meta.id.to_s == base_id.to_s ||
            candidate_meta.part.to_s == base_id.to_s
        end
      end

      def merged_frontmatter(base, meta)
        copy = meta.dup
        INHERITED_FRONTMATTER.each do |attr|
          current = copy.public_send(attr)
          next unless empty_value?(current)

          incoming = base.public_send(attr)
          copy.public_send("#{attr}=", incoming) unless empty_value?(incoming)
        end
        copy
      end

      def empty_value?(value)
        value.nil? || (value.is_a?(Array) && value.empty?) ||
          (value.is_a?(String) && value.empty?)
      end

      def assign_configuration(document)
        book = @book || document.book
        return document unless book

        copy = document.dup
        copy.book = book
        copy
      end

      def merged_layers(document)
        layers = Array(document.book&.layers) + Array(document.layers)
        by_name = {}
        order = []
        layers.each do |layer|
          key = layer.name.to_s
          order << key unless by_name.key?(key)
          by_name[key] = layer
        end
        order.each_with_index.map { |key, index| [by_name[key], index] }
             .sort_by { |layer, index| [layer.order.to_i, index] }
             .map(&:first)
      end

      def merged_parts(document)
        configs = Array(document.book&.parts)
        documents = Array(document.parts) + @parts
        seen = {}
        selected = documents.each_with_index.filter_map do |doc, index|
          key = doc.frontmatter&.id.to_s
          key = "index-#{index}" if key.empty?
          next if seen[key]

          seen[key] = true
          config = config_for_part(doc, configs)
          order = config&.order || config&.part || (1_000_000 + index)
          [order, index, doc]
        end
        selected.sort_by { |order, index, _| [order, index] }.map { |_, _, doc| doc }
      end

      def config_for_part(document, configs)
        meta = document.frontmatter
        return nil unless meta

        configs.find do |config|
          (!config.id.to_s.empty? && config.id.to_s == meta.id.to_s) ||
            (!config.part.nil? && config.part.to_s == meta.part.to_s)
        end
      end

      def merged_lexicons(document)
        merge_tables(Array(document.book&.lexicons) + Array(document.lexicons) + @lexicons)
      end

      def merged_registries(document)
        merge_tables(Array(document.book&.registries) + Array(document.registries) + @registries)
      end

      def merge_tables(tables)
        by_key = {}
        order = []
        tables.each do |table|
          key = [table.id, table.name].compact.map(&:to_s).find { |v| !v.empty? } || table.object_id.to_s
          order << key unless by_key.key?(key)
          by_key[key] = table
        end
        order.map { |key| by_key[key] }.sort_by { |table| [table.id.to_s, table.name.to_s] }
      end

      def resolve_references(document)
        copy = document.dup
        copy.sections = Array(document.sections).map do |section|
          resolved_section = section.dup
          resolved_section.entries = Array(section.entries).map do |entry|
            resolve_entry(entry, document)
          end
          resolved_section
        end
        copy
      end

      def resolve_entry(entry, document)
        original = Array(entry.params)
        resolved = original.map { |param| resolve_param(param, document) }
        return entry if resolved.each_with_index.all? { |param, i| param.equal?(original[i]) }

        copy = entry.dup
        copy.params = resolved
        copy
      end

      def resolve_param(param, document)
        kind = param.key.to_s.downcase
        return param unless %w[lexicon lexicons registry registries].include?(kind)

        name, key = param.value.to_s.split(/[:.]/, 2)
        return param if key.nil?

        record = lookup_reference(kind, name, key, document)
        return param unless record

        value = record.value.to_s
        value = record.target.to_s if value.empty?
        return param if value.empty?

        copy = param.dup
        copy.resolved_value = value
        copy
      end

      def lookup_reference(kind, name, key, document)
        tables = if %w[lexicon lexicons].include?(kind)
                   Array(document.lexicons) + Array(document.book&.lexicons)
                 else
                   Array(document.registries) + Array(document.book&.registries)
                 end
        table = tables.find do |candidate|
          [candidate.id, candidate.name].compact.map(&:to_s).include?(name.to_s)
        end
        Array(table&.entries).find { |entry| entry.key.to_s == key.to_s }
      end
    end
  end
end
