# frozen_string_literal: true

module Ceradoc
  module Cham
    module Transform
      class ToCoreModel
        def self.transform(document)
          new.transform(document)
        end

        def transform(document)
          frontmatter = document.frontmatter
          children = []
          fm_block = frontmatter_block(frontmatter, document)
          children << fm_block if fm_block
          children.concat(Array(document.text_blocks).map do |block|
            Ceradoc::CoreModel::ParagraphBlock.new(
              content: block.text,
              children: [Ceradoc::CoreModel::TextContent.new(text: block.text)],
              source_line: block.line_start
            )
          end)

          core = Ceradoc::CoreModel::DocumentElement.new(
            id: frontmatter&.id,
            title: frontmatter&.title,
            children: children
          )
          add_metadata(core, frontmatter)
          add_annotations(core, document)
          add_markers(core, document)
          add_text_sections(core, document)
          core
        end

        private

        def frontmatter_block(frontmatter, document)
          return nil unless frontmatter

          data = frontmatter.to_hash
          data['book'] = document.book.to_hash if document.book
          data['layers'] = Array(document.layers).map(&:to_hash) unless Array(document.layers).empty?
          data['lexicons'] = Array(document.lexicons).map(&:to_hash) unless Array(document.lexicons).empty?
          data['registries'] = Array(document.registries).map(&:to_hash) unless Array(document.registries).empty?
          Ceradoc::CoreModel::FrontmatterBlock::Codec.from_hash(data)
        end

        def add_metadata(core, frontmatter)
          return unless frontmatter

          metadata = Ceradoc::CoreModel::Metadata.new
          metadata['cham-genre'] = frontmatter.genre if frontmatter.genre
          metadata['cham-title-en'] = frontmatter.title_en if frontmatter.title_en
          metadata['cham-dynasty'] = frontmatter.date&.dynasty if frontmatter.date&.dynasty
          metadata['cham-era'] = frontmatter.date&.era if frontmatter.date&.era
          core.attributes = metadata unless metadata.entries.to_a.empty?
        end

        def add_annotations(core, document)
          spans = []
          Array(document.sections).each do |section|
            meta = section.meta
            Array(section.entries).each do |entry|
              spans << Ceradoc::CoreModel::AnnotationSpan.new(
                section_name: section.name,
                target: serialize_target(entry.target),
                kind: entry.kind,
                marker_id: entry.target&.marker_id,
                params: Array(entry.params).map do |param|
                  Ceradoc::CoreModel::AnnotationParam.new(key: param.key, value: param.value)
                end,
                extra_params: Array(meta&.extra).map do |param|
                  Ceradoc::CoreModel::AnnotationParam.new(key: param.key, value: param.value)
                end,
                headword: entry.headword,
                value: entry.value,
                contributor: meta&.contributor,
                role: meta&.role,
                dynasty: meta&.dynasty,
                era: meta&.era,
                era_code: meta&.era_code,
                era_year: meta&.era_year,
                iso: meta&.iso,
                nature: meta&.nature,
                line: entry.line,
                column: entry.column
              )
            end
          end
          core.annotations = spans unless spans.empty?
        end

        def add_markers(core, document)
          markers = Array(document.markers).map do |marker|
            Ceradoc::CoreModel::AnnotationMarker.new(
              id: marker.id, section_index: marker.section_index,
              block_index: marker.block_index,
              block_index_in_section: marker.block_index_in_section,
              offset: marker.offset, length: marker.length,
              text: marker.text, line: marker.line, column: marker.column
            )
          end
          core.annotation_markers = markers unless markers.empty?
        end

        def add_text_sections(core, document)
          sections = Array(document.text_sections).map do |section|
            Ceradoc::CoreModel::AnnotationTextSection.new(
              level: section.level, label: section.label, index: section.index,
              start_block: section.start_block, end_block: section.end_block
            )
          end
          core.annotation_text_sections = sections unless sections.empty?
        end

        def serialize_target(target)
          case target&.type
          when 'marker' then "{#{target.marker_id}}"
          when 'title' then '@title'
          when 'full' then '@full'
          when 'verse'
            ending = target.end_offset ? "-#{target.end_offset}" : ''
            "@verse:#{target.line}:#{target.char || 0}#{ending}"
          when 'verse-all' then "@v:#{target.line}"
          when 'text'
            prefix = target.verse_hint ? "@#{target.verse_hint}" : '@'
            "#{prefix}[#{target.quote}]"
          else nil
          end
        end
      end

      class FromCoreModel
        def self.transform(core)
          new.transform(core)
        end

        def transform(core)
          hash = frontmatter_hash(core)
          frontmatter, config = build_frontmatter(core, hash)
          blocks = collect_paragraphs(core).map.with_index do |paragraph, index|
            text = paragraph.content.to_s
            text = paragraph.flat_text if text.empty?
            marker = marker_for_block(core, index)
            Model::TextBlock.new(
              section_index: marker&.section_index || 0,
              block_index_in_section: marker&.block_index_in_section || index,
              text: text,
              display: text,
              source: text,
              line_start: paragraph.source_line,
              line_end: paragraph.source_line
            )
          end

          Model::Document.new(
            frontmatter: frontmatter,
            text_blocks: blocks,
            markers: markers_from_core(core),
            text_sections: text_sections_from_core(core),
            sections: transform_annotations(core),
            representation: config[:representation] || 'markdown',
            book: config[:book],
            layers: config[:layers],
            lexicons: config[:lexicons],
            registries: config[:registries]
          )
        end

        private

        def frontmatter_hash(core)
          fm = frontmatter_block(core)
          return nil unless fm

          Ceradoc::CoreModel::FrontmatterBlock::Codec.to_hash(fm)
        end

        def frontmatter_block(core)
          return nil unless core.is_a?(Ceradoc::CoreModel::DocumentElement)

          Array(core.children).find do |child|
            child.is_a?(Ceradoc::CoreModel::FrontmatterBlock)
          end
        end

        def marker_for_block(core, index)
          return nil unless core.is_a?(Ceradoc::CoreModel::DocumentElement)

          Array(core.annotation_markers).find { |marker| marker.block_index == index }
        end

        def build_frontmatter(core, hash)
          if hash
            data = deep_stringify(hash)
            config = extract_configuration(data)
            meta = Model::Frontmatter.from_hash(data)
            meta.id = core.id if meta.id.to_s.empty? && core.id
            meta.title = core.title if meta.title.to_s.empty? && core.title
            meta.type = if data.key?('base')
                          'secondary'
                        elsif data.key?('part')
                          'part'
                        else
                          'primary'
                        end
            [meta, config]
          else
            build_fallback_frontmatter(core)
          end
        end

        def build_fallback_frontmatter(core)
          metadata = core.attributes
          metadata = nil unless metadata.is_a?(CoreModel::Metadata)
          date = nil
          if metadata && (metadata['cham-dynasty'] || metadata['cham-era'])
            date = Model::Date.new(
              dynasty: metadata['cham-dynasty'], era: metadata['cham-era']
            )
          end
          meta = Model::Frontmatter.new(
            type: 'primary', id: core.id, title: core.title,
            title_en: metadata && metadata['cham-title-en'],
            genre: metadata && metadata['cham-genre'],
            date: date
          )
          [meta, { book: nil, layers: [], lexicons: [], registries: [] }]
        end

        def extract_configuration(data)
          book_raw = data.delete('book')
          layers_raw = data.delete('layers')
          lexicons_raw = data.delete('lexicons') || data.delete('lexicon')
          registries_raw = data.delete('registries') || data.delete('registry')
          {
            book: book_raw.is_a?(Hash) ? Model::BookConfiguration.from_hash(book_raw) : nil,
            layers: build_collection(layers_raw, Model::Layer),
            lexicons: build_collection(lexicons_raw, Model::Lexicon),
            registries: build_collection(registries_raw, Model::Registry)
          }
        end

        def build_collection(raw, klass)
          Array(raw).filter_map do |entry|
            next unless entry.is_a?(Hash)

            klass.from_hash(entry)
          end
        end

        def deep_stringify(value)
          case value
          when Hash
            value.each_with_object({}) do |(key, item), out|
              out[key.to_s] = deep_stringify(item)
            end
          when Array
            value.map { |item| deep_stringify(item) }
          else
            value
          end
        end

        def markers_from_core(core)
          return [] unless core.is_a?(Ceradoc::CoreModel::DocumentElement)

          Array(core.annotation_markers).map do |marker|
            Model::Marker.new(
              id: marker.id, section_index: marker.section_index,
              block_index: marker.block_index,
              block_index_in_section: marker.block_index_in_section,
              offset: marker.offset, length: marker.length,
              text: marker.text, line: marker.line, column: marker.column
            )
          end
        end

        def text_sections_from_core(core)
          return [] unless core.is_a?(Ceradoc::CoreModel::DocumentElement)

          Array(core.annotation_text_sections).map do |section|
            Model::TextSection.new(
              level: section.level, label: section.label, index: section.index,
              start_block: section.start_block, end_block: section.end_block
            )
          end
        end

        def collect_paragraphs(node, acc = [])
          return acc unless node.is_a?(Ceradoc::CoreModel::Base)
          return acc if node.is_a?(Ceradoc::CoreModel::FrontmatterBlock)

          acc << node if node.is_a?(Ceradoc::CoreModel::ParagraphBlock)
          Array(node.children).each { |child| collect_paragraphs(child, acc) } if node.is_a?(Ceradoc::CoreModel::HasChildren)
          acc
        end

        def transform_annotations(core)
          spans = core.is_a?(CoreModel::DocumentElement) ? Array(core.annotations) : []
          grouped = spans.group_by(&:section_name)
          grouped.map do |name, group|
            first = group.first
            meta = Model::AnnotationSectionMeta.new(
              contributor: first.contributor, role: first.role,
              dynasty: first.dynasty, era: first.era, era_code: first.era_code,
              era_year: first.era_year, iso: first.iso, nature: first.nature,
              extra: Array(first.extra_params).map do |param|
                Model::AnnotationParam.new(key: param.key, value: param.value)
              end
            )
            entries = group.map do |span|
              Model::AnnotationEntry.new(
                target: parse_target(span),
                kind: span.kind,
                params: Array(span.params).map do |param|
                  Model::AnnotationParam.new(key: param.key, value: param.value)
                end,
                headword: span.headword,
                value: span.value,
                line: span.line,
                column: span.column
              )
            end
            line = group.filter_map(&:line).min
            Model::AnnotationSection.new(name: name || '注釋', meta: meta,
                                         entries: entries, line: line, column: 1)
          end
        end

        def parse_target(span)
          raw = span.target.to_s
          if (match = /\A\{(\d+)\}\z/.match(raw))
            Model::AnnotationTarget.new(type: 'marker', marker_id: match[1].to_i)
          elsif raw == '@title'
            Model::AnnotationTarget.new(type: 'title')
          elsif raw == '@full'
            Model::AnnotationTarget.new(type: 'full')
          elsif (match = /\A@verse:(\d+):(\d+)(?:-(\d+))?\z/.match(raw))
            Model::AnnotationTarget.new(type: 'verse', line: match[1].to_i,
                                        char: match[2].to_i, end_offset: match[3]&.to_i)
          elsif (match = /\A@v:(\d+)\z/.match(raw))
            Model::AnnotationTarget.new(type: 'verse-all', line: match[1].to_i)
          elsif (match = /\A@(\d*)\[(.*)\]\z/.match(raw))
            Model::AnnotationTarget.new(
              type: 'text', quote: match[2],
              verse_hint: match[1].empty? ? nil : match[1].to_i
            )
          else
            Model::AnnotationTarget.new(type: 'marker', marker_id: span.marker_id)
          end
        end
      end
    end
  end
end
