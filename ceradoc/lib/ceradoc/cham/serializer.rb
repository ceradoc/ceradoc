# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Cham
    # Serializes the shared CHAM model to either native CHAM representation
    # (cham.md / cham.adoc). Serialization is deliberately kept out of the
    # model classes.
    class Serializer
      def initialize(representation: nil)
        @representation = representation
      end

      def serialize(document)
        model = document.is_a?(Ceradoc::CoreModel::Base) ? Transform::FromCoreModel.transform(document) : document
        representation = normalize_representation(@representation || model.representation)
        parts = [frontmatter(model.frontmatter, model)]
        text = serialize_text_blocks(model)
        parts << text unless text.empty?

        model.sections.each do |section|
          parts << ''
          parts << serialize_section(section, representation)
        end

        parts.join("\n\n")
      end

      private

      def normalize_representation(value)
        value.to_s == 'adoc' ? 'adoc' : 'markdown'
      end

      def frontmatter(meta, document = nil)
        meta ||= Model::Frontmatter.new
        data = meta.to_hash
        add_configuration(data, document)
        yaml = YAML.dump(data).sub(/\A---\s*\n/, '').rstrip
        "---\n#{yaml}\n---"
      end

      def add_configuration(data, document)
        return unless document

        data['book'] = document.book.to_hash if document.book
        layers = Array(document.layers)
        data['layers'] = layers.map(&:to_hash) unless layers.empty?
        lexicons = Array(document.lexicons)
        data['lexicons'] = lexicons.map(&:to_hash) unless lexicons.empty?
        registries = Array(document.registries)
        data['registries'] = registries.map(&:to_hash) unless registries.empty?
      end

      def serialize_text_blocks(document)
        blocks = Array(document.text_blocks)
        return '' if blocks.empty?

        markers_by_block = Hash.new { |h, k| h[k] = [] }
        Array(document.markers).each { |marker| markers_by_block[marker.block_index] << marker }
        sections_by_start = Array(document.text_sections).to_h { |section| [section.start_block, section] }

        lines = []
        previous_section = blocks.first.section_index
        blocks.each_with_index do |block, index|
          if index.positive?
            lines << ''
            lines << '' if block.section_index != previous_section || sections_by_start[index]
          end

          if (text_section = sections_by_start[index])
            label = text_section.label ? ":#{text_section.label}" : ''
            lines << "### #{text_section.level}#{label}"
            lines << ''
          end

          markers = markers_by_block[index].sort_by { |m| [m.offset, m.id] }
          lines << insert_markers(block.text.to_s, markers)
          previous_section = block.section_index
        end
        lines.join("\n")
      end

      def insert_markers(text, markers)
        events = Hash.new { |h, k| h[k] = { closes: [], opens: [] } }
        markers.each do |marker|
          next unless marker.length.to_i.positive?

          events[marker.offset][:opens] << marker.id
          events[marker.offset + marker.length][:closes] << marker.id
        end
        return text if events.empty?

        result = +''
        (0..text.length).each do |offset|
          if events.key?(offset)
            closes = events[offset][:closes].sort.reverse
            opens = events[offset][:opens].sort
            closes.each { |id| result << "{/#{id}}" }
            opens.each { |id| result << "{#{id}}" }
          end
          result << text[offset] if offset < text.length
        end
        result
      end

      def serialize_section(section, representation)
        heading = representation == 'adoc' ? '==' : '##'
        lines = ["#{heading} #{section.name}"]
        meta = section.meta || Model::AnnotationSectionMeta.new
        [
          ['contributor', meta.contributor], ['role', meta.role],
          ['dynasty', meta.dynasty], ['era', meta.era],
          ['eraCode', meta.era_code], ['era_year', meta.era_year],
          ['iso', meta.iso], ['nature', meta.nature]
        ].each do |key, value|
          lines << "@#{key}: #{value}" unless value.nil?
        end
        Array(meta.extra).each do |param|
          lines << "@#{param.key}: #{param.value}"
        end

        Array(section.entries).each do |entry|
          lines << ''
          lines << serialize_entry(entry)
        end
        lines.join("\n")
      end

      def serialize_entry(entry)
        target = serialize_target(entry.target)
        params = Array(entry.params).map { |p| "#{p.key}:#{p.value}" }
        param_text = params.empty? ? '' : " #{params.join(' ')}"
        "#{target} #{entry.kind}#{param_text} #{serialize_bracket(entry.value.to_s, entry.headword)}"
      end

      def serialize_target(target)
        case target.type
        when 'marker' then "{#{target.marker_id}}"
        when 'title' then '@title'
        when 'full' then '@full'
        when 'verse'
          ending = target.end_offset ? "-#{target.end_offset}" : ''
          "@verse:#{target.line}:#{target.char || 0}#{ending}"
        when 'verse-all'
          "@v:#{target.line}"
        when 'text'
          prefix = target.verse_hint ? "@#{target.verse_hint}" : '@'
          "#{prefix}[#{target.quote}]"
        else
          raise ArgumentError, "Unknown CHAM target type: #{target.type.inspect}"
        end
      end

      def serialize_bracket(value, headword)
        headword_part = headword ? "[#{headword}]" : ''
        if value.include?("\n")
          clean = value.sub(/\A\n+/, '').sub(/\n+\z/, '')
          "#{headword_part}[\n#{clean}\n]"
        elsif headword
          "[#{headword}][#{value}]"
        else
          "[#{value}]"
        end
      end
    end
  end
end
