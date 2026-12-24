# frozen_string_literal: true

require 'parsanol/parg'
require 'yaml'

module Ceradoc
  module Cham
    # Parses CHAM's two native syntax representations into one typed model.
    # Tokenization is declared in ceradoc-cham.parg (consumed through the
    # sealed PARG artifact); the line-oriented typed model hydration
    # (frontmatter, blank-line block semantics, zero-width markers,
    # annotation sections/entries) stays here and never emits formats.
    class Parser
      include MarkerScanner

      GRAMMAR_DIR = File.expand_path('../../../grammar', __dir__).freeze
      SOURCE_PATH = File.join(GRAMMAR_DIR, 'ceradoc-cham.parg').freeze
      ARTIFACT_PATH = File.join(GRAMMAR_DIR, 'ceradoc-cham.artifact.json').freeze
      ANNOTATION_HEADING = /\A(?:##|==)\s+(.*)\z/
      STRUCTURAL_HEADING = /\A(?:###|===)\s+(.*)\z/
      METADATA_LINE = /\A@([A-Za-z0-9_]+):\s*(.*)\z/
      ANNOTATION_TARGET_LINE = /\A@(?:title(?:\s|\z)|full(?:\s|\z)|verse:|position:|v:|\d+\[|\[)/
      CONFIG_KEYS = %w[book layers lexicon lexicons registry registries].freeze

      def initialize(representation: nil, markup_profile: nil)
        @representation = representation
        @markup_profile = MarkupProfile.resolve(markup_profile)
        @diagnostics = []
      end

      def parse(source)
        text = tokenized_source(source.to_s)
        text = text.sub(/\A﻿/, '')
        text = @markup_profile.normalize_markers(text) if @markup_profile
        @diagnostics = []
        meta_text, body, body_start_line = split_frontmatter(text)
        representation = normalize_representation(@representation, body)
        frontmatter, config = build_frontmatter(meta_text)
        text_body, annotation_body, annotation_line = split_body_and_annotations(
          body, representation, body_start_line
        )
        blocks, markers, sections = parse_text_body(text_body, representation, body_start_line)
        annotation_sections = parse_annotation_sections(annotation_body, representation,
                                                        annotation_line)

        Model::Document.new(
          frontmatter: frontmatter,
          text_blocks: blocks,
          markers: markers,
          text_sections: sections,
          sections: annotation_sections,
          representation: representation,
          book: config[:book],
          layers: config[:layers],
          lexicons: config[:lexicons],
          registries: config[:registries],
          diagnostics: @diagnostics
        )
      end

      private

      def artifact
        @artifact ||= Parsanol::PARG::Artifact.load(ARTIFACT_PATH)
      end

      # Re-join the PARG line tokens into the exact source text: the
      # artifact is the tokenizer/gate, the typed hydration below reads the
      # re-joined lines.
      def tokenized_source(source)
        return '' if source.empty?

        raw = artifact.parse('document', source)
        Array(raw).map { |entry| entry.is_a?(Hash) ? entry.values.first.to_s : entry.to_s }.join
      rescue StandardError
        source
      end

      def add_diagnostic(code, message, line:, column: nil, severity: 'error')
        @diagnostics << Ceradoc::Lint::Diagnostic.new(
          code: code, anchor: 'cham', line: line, column: column,
          severity: severity, message: message
        )
      end

      def normalize_representation(representation, body)
        return representation.to_s if representation

        return 'adoc' if body.lines.any? { |line| line.match?(/\A==\s+/) }

        'markdown'
      end

      def split_frontmatter(source)
        return ['', source, 1] unless source.start_with?('---')

        # Frontmatter delimiter must be a line of exactly three dashes.
        lines = source.lines
        return ['', source, 1] unless lines.first.to_s.strip == '---'

        end_index = lines[1..].index { |line| line.strip == '---' }
        return ['', source, 1] unless end_index

        end_index += 1
        meta = lines[1...end_index].join
        body = lines[(end_index + 1)..].to_a.join
        [meta, body, end_index + 2]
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
        config = extract_configuration(normalized)
        model = Model::Frontmatter.from_hash(normalized)
        model.type = if raw.key?('base')
                       'secondary'
                     elsif raw.key?('part')
                       'part'
                     else
                       'primary'
                     end
        [model, config]
      rescue Psych::SyntaxError => e
        raise ParseError, "invalid CHAM frontmatter: #{e.message}"
      end

      def extract_configuration(hash)
        book_raw = hash.delete('book')
        layers_raw = hash.delete('layers')
        lexicons_raw = hash.delete('lexicons') || hash.delete('lexicon')
        registries_raw = hash.delete('registries') || hash.delete('registry')
        {
          book: build_book_configuration(book_raw),
          layers: build_layers(layers_raw),
          lexicons: build_collection(lexicons_raw, Model::Lexicon),
          registries: build_collection(registries_raw, Model::Registry)
        }
      end

      def build_book_configuration(raw)
        return nil unless raw.is_a?(Hash)

        Model::BookConfiguration.from_hash(stringify_keys(raw))
      end

      def build_layers(raw)
        Array(raw).filter_map do |entry|
          next unless entry.is_a?(Hash)

          Model::Layer.from_hash(stringify_keys(entry))
        end
      end

      def build_collection(raw, klass)
        Array(raw).filter_map do |entry|
          next unless entry.is_a?(Hash)

          klass.from_hash(stringify_keys(entry))
        end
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

      def split_body_and_annotations(body, representation, base_line = 1)
        lines = body.lines
        split_index = lines.index do |line|
          representation == 'adoc' ? line.start_with?('== ') : line.start_with?('## ')
        end
        return [body, '', base_line] unless split_index

        [lines[0...split_index].join, lines[split_index..].join, base_line + split_index]
      end

      # ---- text blocks and markers -------------------------------------

      def parse_text_body(body, _representation, base_line = 1)
        blocks = []
        markers = []
        text_sections = []
        section_parts = body.split(/\n{3,}/)
        global_block_index = 0
        section_block_counts = Hash.new(0)
        active_text_section_index = nil
        section_counter = 0
        current_line = base_line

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
            clean, positions = parse_markers(trimmed, line_start: block_line_start)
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
                                           global_block_index, block_index_in_section))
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

      # ---- annotation sections and entries ------------------------------

      def parse_annotation_sections(body, representation, base_line = 1)
        lines = body.lines.map(&:chomp)
        sections = []
        index = 0
        while index < lines.length
          line = lines[index]
          line_number = base_line + index
          if (heading = annotation_heading(line, representation))
            index += 1
            meta, index = parse_section_meta(lines, index)
            entries, index = parse_section_entries(lines, index, representation, base_line)
            sections << Model::AnnotationSection.new(
              name: heading, meta: meta, entries: entries,
              line: line_number, column: 1
            )
          else
            if line.start_with?('@', '{')
              add_diagnostic('CHAM009', 'malformed CHAM annotation content',
                             line: line_number, column: 1)
            end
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

      def parse_section_entries(lines, index, representation, base_line = 1)
        entries = []
        pending = nil
        pending_line = nil
        pending_column = nil
        while index < lines.length
          line = lines[index]
          line_number = base_line + index
          break if annotation_heading(line, representation)

          if pending
            if line.strip == ']'
              pending += "\n]"
              entry = parse_annotation_entry(pending,
                                             line_number: pending_line,
                                             column: pending_column || 1)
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
            pending_line = line_number
            pending_column = 1
          else
            entry = parse_annotation_entry(trimmed, line_number: line_number, column: 1)
            entries << entry if entry
          end
          index += 1
        end
        if pending
          add_diagnostic('CHAM008', 'unclosed annotation bracket value',
                         line: pending_line, column: pending_column)
        end

        [entries, index]
      end

      def unbalanced_brackets?(line)
        line.count('[') > line.count(']')
      end

      def parse_annotation_entry(line, line_number: nil, column: nil)
        target, consumed = parse_target(line)
        if target.nil?
          if line.start_with?('@', '{')
            add_diagnostic('CHAM009', 'malformed CHAM annotation target',
                           line: line_number, column: column)
          end
          return nil
        end

        rest = line[consumed..].to_s.lstrip
        kind_match = /\A([\w-]+)\s*/.match(rest)
        unless kind_match
          add_diagnostic('CHAM006', 'annotation entry missing kind',
                         line: line_number, column: column)
          return nil
        end

        kind = kind_match[1]
        rest = rest[kind_match[0].length..].to_s
        params, rest = parse_params(rest)
        bracket = parse_bracket_value(rest, line_number: line_number, column: column)
        Model::AnnotationEntry.new(
          target: target, kind: kind, params: params,
          headword: bracket[:headword], value: bracket[:value],
          line: line_number, column: column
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

      def parse_bracket_value(text, line_number: nil, column: nil)
        text = text.to_s.lstrip
        return { value: '' } unless text.start_with?('[')

        first_end = find_matching_bracket(text, 0)
        if first_end.negative?
          add_diagnostic('CHAM008', 'unclosed annotation bracket value',
                         line: line_number, column: column)
          return { value: '' }
        end

        first = text[1...first_end]
        after_first = text[(first_end + 1)..].to_s.lstrip
        if after_first.start_with?('[')
          second_end = find_matching_bracket(after_first, 0)
          if second_end.negative?
            add_diagnostic('CHAM008', 'unclosed annotation bracket value',
                           line: line_number, column: column)
            return { headword: first, value: '' }
          end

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
