# frozen_string_literal: true

require 'yaml'

module Ceradoc
  module Cham
    # Parses CHAM's two native syntax representations into one typed model.
    # The syntax is line-oriented (frontmatter, blank-line block semantics,
    # zero-width markers, annotation sections/entries); model hydration and
    # serialization are kept out of the model classes.
    class Parser
      ANNOTATION_HEADING = /\A(?:##|==)\s+(.*)\z/
      STRUCTURAL_HEADING = /\A(?:###|===)\s+(.*)\z/
      METADATA_LINE = /\A@([A-Za-z0-9_]+):\s*(.*)\z/
      ANNOTATION_TARGET_LINE = /\A@(?:title(?:\s|\z)|full(?:\s|\z)|verse:|position:|v:|\d+\[|\[)/

      def initialize(representation: nil, markup_profile: nil)
        @representation = representation
        @markup_profile = MarkupProfile.resolve(markup_profile)
      end

      def parse(source)
        text = source.to_s.sub(/\A﻿/, '')
        text = @markup_profile.normalize_markers(text) if @markup_profile
        meta_text, body = split_frontmatter(text)
        representation = normalize_representation(@representation, body)
        frontmatter = build_frontmatter(meta_text)
        text_body, annotation_body = split_body_and_annotations(body, representation)
        blocks, markers, sections = parse_text_body(text_body, representation)
        annotation_sections = parse_annotation_sections(annotation_body, representation)

        Model::Document.new(
          frontmatter: frontmatter,
          text_blocks: blocks,
          markers: markers,
          text_sections: sections,
          sections: annotation_sections,
          representation: representation
        )
      end

      private

      def normalize_representation(representation, body)
        return representation.to_s if representation

        return 'adoc' if body.lines.any? { |line| line.match?(/\A==\s+/) }

        'markdown'
      end

      def split_frontmatter(source)
        return ['', source] unless source.start_with?('---')

        # Frontmatter delimiter must be a line of exactly three dashes.
        lines = source.lines
        return ['', source] unless lines.first.to_s.strip == '---'

        end_index = lines[1..].index { |line| line.strip == '---' }
        return ['', source] unless end_index

        end_index += 1
        meta = lines[1...end_index].join
        body = lines[(end_index + 1)..].to_a.join
        [meta, body]
      end

      def build_frontmatter(meta_text)
        raw = if meta_text.to_s.strip.empty?
                {}
              else
                YAML.safe_load(meta_text, permitted_classes: [::Date, ::Time],
                                          aliases: false) || {}
              end
        raw = {} unless raw.is_a?(Hash)
        normalized = normalize_frontmatter_hash(raw)
        model = Model::Frontmatter.from_hash(normalized)
        model.type = if raw.key?('base')
                       'secondary'
                     elsif raw.key?('part')
                       'part'
                     else
                       'primary'
                     end
        model
      rescue Psych::SyntaxError => e
        raise ParseError, "invalid CHAM frontmatter: #{e.message}"
      end

      def normalize_frontmatter_hash(raw)
        hash = stringify_keys(raw)
        normalize_alias_key!(hash, 'era_code', 'eraCode')
        normalize_alias_key!(hash, 'title_en', 'title-en')
        normalize_date_hash!(hash)
        normalize_source_hash!(hash)
        normalize_entry_list!(hash, 'contributors', %w[ref])
        normalize_entry_list!(hash, 'hierarchy', %w[level index])
        hash
      end

      def stringify_keys(hash)
        hash.transform_keys(&:to_s)
      end

      def normalize_alias_key!(hash, legacy, canonical)
        return unless hash.key?(legacy)

        hash[canonical] = hash.delete(legacy) unless hash.key?(canonical)
      end

      def normalize_date_hash!(hash)
        if hash['date'].is_a?(Hash)
          date = stringify_keys(hash['date'])
          normalize_alias_key!(date, 'era_code', 'eraCode')
          hash['date'] = date
        else
          hash.delete('date')
        end
      end

      def normalize_source_hash!(hash)
        if hash['source'].is_a?(Hash)
          source = stringify_keys(hash['source'])
          normalize_alias_key!(source, 'text_ref', 'textRef')
          normalize_alias_key!(source, 'piece_ref', 'pieceRef')
          hash['source'] = source
        else
          hash.delete('source')
        end
      end

      def normalize_entry_list!(hash, key, required_keys)
        entries = Array(hash[key]).filter_map do |entry|
          next unless entry.is_a?(Hash)

          item = stringify_keys(entry)
          next unless required_keys.all? { |required| item.key?(required) }

          item
        end
        if entries.empty?
          hash.delete(key)
        else
          hash[key] = entries
        end
      end

      def integer_or_nil(value)
        return nil if value.nil?
        return value if value.is_a?(Integer)

        Integer(value.to_s, 10)
      rescue ArgumentError
        nil
      end

      def split_body_and_annotations(body, representation)
        lines = body.lines
        split_index = lines.index do |line|
          representation == 'adoc' ? line.start_with?('== ') : line.start_with?('## ')
        end
        return [body, ''] unless split_index

        [lines[0...split_index].join, lines[split_index..].join]
      end

      # ---- text blocks and markers -------------------------------------

      def parse_text_body(body, _representation)
        blocks = []
        markers = []
        text_sections = []
        section_parts = body.split(/\n{3,}/)
        global_block_index = 0
        section_block_counts = Hash.new(0)
        active_text_section_index = nil
        section_counter = 0
        current_line = 1

        section_parts.each_with_index do |section_text, section_index|
          trimmed_section = section_text.strip
          if trimmed_section.empty?
            current_line += section_text.split("\n").length
            next
          end

          block_line_start = current_line
          section_text.split(/\n{2}/).each do |block_source|
            trimmed = block_source.strip
            lines_in_block = block_source.split("\n").length
            if trimmed.empty?
              block_line_start += lines_in_block
              next
            end

            if (header = parse_structural_heading(trimmed))
              text_sections[active_text_section_index].end_block = global_block_index if active_text_section_index
              section_counter += 1
              active_text_section_index = text_sections.length
              text_sections << Model::TextSection.new(
                level: header[:level], label: header[:label], index: section_counter,
                start_block: global_block_index, end_block: -1
              )
              block_line_start += lines_in_block + 1
              next
            end

            block_index_in_section = section_block_counts[section_index]
            section_block_counts[section_index] += 1
            clean, positions = parse_markers(trimmed)
            flat_text = clean.delete("\n")
            block = Model::TextBlock.new(
              section_index: section_index,
              block_index_in_section: block_index_in_section,
              text: flat_text,
              display: clean,
              source: trimmed,
              line_start: block_line_start,
              line_end: block_line_start + lines_in_block - 1,
              text_section_index: active_text_section_index
            )
            blocks << block
            markers.concat(extract_markers(positions, clean, flat_text, section_index,
                                           global_block_index))
            global_block_index += 1
            block_line_start += lines_in_block + 1
          end
          current_line = block_line_start + 1
        end

        text_sections[active_text_section_index].end_block = global_block_index if active_text_section_index
        [blocks, markers, text_sections]
      end

      def parse_structural_heading(trimmed)
        return nil if trimmed.include?("\n")

        match = STRUCTURAL_HEADING.match(trimmed)
        return nil unless match

        content = match[1].strip
        colon = content.index(/[：:]/)
        if colon
          { level: content[0...colon].strip, label: non_empty(content[(colon + 1)..]) }
        else
          space = content.index(' ')
          if space
            { level: content[0...space].strip, label: non_empty(content[(space + 1)..]) }
          else
            { level: content }
          end
        end
      end

      def parse_markers(source)
        positions = []
        chars = []
        index = 0
        while index < source.length
          if source[index] == '{' && (close_index = source.index('}', index))
            inner = source[(index + 1)...close_index]
            parsed = marker_token(inner)
            if parsed
              positions << { id: parsed[:id], type: parsed[:type], offset: chars.length }
              index = close_index + 1
              next
            end
          end
          chars << source[index]
          index += 1
        end
        [chars.join, positions]
      end

      def marker_token(inner)
        if inner.start_with?('/')
          number = inner[1..]
          return { id: number.to_i, type: :close } if number.match?(/\A\d+\z/)
        elsif inner.match?(/\A\d+\z/)
          return { id: inner.to_i, type: :open }
        end
        nil
      end

      def extract_markers(positions, clean, flat_text, section_index, block_index)
        open_positions = {}
        close_positions = {}
        positions.each do |pos|
          if pos[:type] == :open
            open_positions[pos[:id]] = pos[:offset]
          else
            close_positions[pos[:id]] = pos[:offset]
          end
        end

        (open_positions.keys | close_positions.keys).filter_map do |id|
          open_offset = open_positions[id]
          close_offset = close_positions[id]
          if open_offset && close_offset
            flat_open = clean[0, open_offset].to_s.delete("\n").length
            flat_close = clean[0, close_offset].to_s.delete("\n").length
            Model::Marker.new(
              id: id, section_index: section_index, block_index: block_index,
              offset: flat_open, length: flat_close - flat_open,
              text: flat_text[flat_open, flat_close - flat_open]
            )
          elsif close_offset
            flat_close = clean[0, close_offset].to_s.delete("\n").length
            Model::Marker.new(id: id, section_index: section_index,
                              block_index: block_index, offset: flat_close,
                              length: 0)
          end
        end
      end

      # ---- annotation sections and entries ------------------------------

      def parse_annotation_sections(body, representation)
        lines = body.lines.map(&:chomp)
        sections = []
        index = 0
        while index < lines.length
          line = lines[index]
          if (heading = annotation_heading(line, representation))
            index += 1
            meta, index = parse_section_meta(lines, index)
            entries, index = parse_section_entries(lines, index, representation)
            sections << Model::AnnotationSection.new(
              name: heading, meta: meta, entries: entries
            )
          else
            index += 1
          end
        end
        sections
      end

      def annotation_heading(line, representation)
        regex = representation == 'adoc' ? /\A==\s+(.*)\z/ : /\A##\s+(.*)\z/
        match = regex.match(line)
        match && match[1].strip
      end

      def parse_section_meta(lines, index)
        meta = Model::AnnotationSectionMeta.new
        extra = []
        while index < lines.length
          line = lines[index]
          break unless line.start_with?('@')
          break if ANNOTATION_TARGET_LINE.match?(line)

          match = METADATA_LINE.match(line)
          break unless match

          key = match[1]
          value = match[2].strip
          case key
          when 'contributor' then meta.contributor = value
          when 'role' then meta.role = value
          when 'dynasty' then meta.dynasty = value
          when 'era' then meta.era = value
          when 'era_code', 'eraCode' then meta.era_code = value
          when 'era_year' then meta.era_year = integer_or_nil(value)
          when 'iso' then meta.iso = integer_or_nil(value)
          when 'nature' then meta.nature = value
          else extra << Model::AnnotationParam.new(key: key, value: value)
          end
          index += 1
        end
        meta.extra = extra unless extra.empty?
        [meta, index]
      end

      def parse_section_entries(lines, index, representation)
        entries = []
        pending = nil
        while index < lines.length
          line = lines[index]
          break if annotation_heading(line, representation)

          if pending
            if line.strip == ']'
              pending += "\n]"
              entry = parse_annotation_entry(pending)
              entries << entry if entry
              pending = nil
            else
              pending += "\n#{line}"
            end
            index += 1
            next
          end

          trimmed = line.strip
          if trimmed.empty?
            index += 1
            next
          end

          if unbalanced_brackets?(trimmed)
            pending = trimmed
          else
            entry = parse_annotation_entry(trimmed)
            entries << entry if entry
          end
          index += 1
        end
        raise ParseError, 'unclosed annotation bracket value' if pending

        [entries, index]
      end

      def unbalanced_brackets?(line)
        line.count('[') > line.count(']')
      end

      def parse_annotation_entry(line)
        target, consumed = parse_target(line)
        return nil unless target

        rest = line[consumed..].to_s.lstrip
        kind_match = /\A([\w-]+)\s*/.match(rest)
        return nil unless kind_match

        kind = kind_match[1]
        rest = rest[kind_match[0].length..].to_s
        params, rest = parse_params(rest)
        bracket = parse_bracket_value(rest)
        Model::AnnotationEntry.new(
          target: target, kind: kind, params: params,
          headword: bracket[:headword], value: bracket[:value]
        )
      end

      def parse_target(line)
        if (match = /\A\{(\d+)\}/.match(line))
          return [Model::AnnotationTarget.new(type: 'marker', marker_id: match[1].to_i), match[0].length]
        end
        return nil unless line.start_with?('@')

        return [Model::AnnotationTarget.new(type: 'title'), 6] if boundary_target?(line, '@title', 6)
        return [Model::AnnotationTarget.new(type: 'full'), 5] if boundary_target?(line, '@full', 5)

        if line.start_with?('@verse:', '@position:')
          prefix = line.start_with?('@verse:') ? '@verse:' : '@position:'
          spec = line[prefix.length..].to_s.split(/\s/, 2).first.to_s
          match = /\A(\d+)(?::(\d+)(?:-(\d+))?)?\z/.match(spec)
          return nil unless match && boundary_at?(line, prefix.length + spec.length)

          target = Model::AnnotationTarget.new(
            type: 'verse', line: match[1].to_i,
            char: match[2] ? match[2].to_i : 0,
            end_offset: match[3]&.to_i
          )
          return [target, prefix.length + spec.length]
        end

        if line.start_with?('@v:')
          spec = line[3..].to_s.split(/\s/, 2).first.to_s
          return nil unless spec.match?(/\A\d+\z/) && boundary_at?(line, 3 + spec.length)

          return [Model::AnnotationTarget.new(type: 'verse-all', line: spec.to_i), 3 + spec.length]
        end

        if (match = /\A@(\d+)\[/.match(line))
          return parse_text_target(line, match[1].to_i, match[0].length)
        end
        return parse_text_target(line, nil, 2) if line.start_with?('@[')

        nil
      end

      def boundary_target?(line, literal, consumed)
        line.start_with?(literal) && boundary_at?(line, consumed)
      end

      def boundary_at?(line, index)
        char = line[index]
        char.nil? || char.match?(/\s/)
      end

      def parse_text_target(line, verse_hint, bracket_start)
        close_index = line.index(']', bracket_start)
        return nil unless close_index

        quote = line[bracket_start...close_index]
        return nil if quote.empty?

        target = Model::AnnotationTarget.new(
          type: 'text', quote: quote, verse_hint: verse_hint
        )
        [target, close_index + 1]
      end

      def parse_params(text)
        params = []
        rest = text.to_s
        while rest.length.positive?
          match = /\A(\w+):(\S+)\s*/.match(rest)
          break unless match

          params << Model::AnnotationParam.new(key: match[1], value: match[2])
          rest = rest[match[0].length..].to_s
        end
        [params, rest]
      end

      def parse_bracket_value(text)
        text = text.to_s.lstrip
        return { value: '' } unless text.start_with?('[')

        first_end = find_matching_bracket(text, 0)
        return { value: '' } if first_end.negative?

        first = text[1...first_end]
        after_first = text[(first_end + 1)..].to_s.lstrip
        if after_first.start_with?('[')
          second_end = find_matching_bracket(after_first, 0)
          return { headword: first, value: '' } if second_end.negative?

          { headword: first, value: after_first[1...second_end] }
        else
          { value: first }
        end
      end

      def find_matching_bracket(text, start)
        return -1 unless text[start] == '['

        after_open = text[(start + 1)..].to_s
        first_close = after_open.index(']')
        first_newline = after_open.index("\n")
        return start + 1 + first_close if first_close && (first_newline.nil? || first_close < first_newline)

        offset = 0
        after_open.split("\n", -1).each do |line|
          return start + 1 + offset + line.index(']') if line.strip == ']'

          offset += line.length + 1
        end

        last_close = after_open.rindex(']')
        last_close ? start + 1 + last_close : -1
      end

      def non_empty(value)
        value.nil? || value.empty? ? nil : value
      end
    end
  end
end
