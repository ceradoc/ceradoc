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
          children = Array(document.text_blocks).map do |block|
            Ceradoc::CoreModel::ParagraphBlock.new(
              content: block.text,
              children: [Ceradoc::CoreModel::TextContent.new(text: block.text)],
              source_line: block.line_start
            )
          end

          core = Ceradoc::CoreModel::DocumentElement.new(
            id: frontmatter&.id,
            title: frontmatter&.title,
            children: children
          )
          add_metadata(core, frontmatter)
          add_annotations(core, document)
          core
        end

        private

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
                headword: entry.headword,
                value: entry.value,
                contributor: meta&.contributor,
                role: meta&.role,
                dynasty: meta&.dynasty,
                era: meta&.era,
                era_code: meta&.era_code,
                era_year: meta&.era_year,
                iso: meta&.iso,
                nature: meta&.nature
              )
            end
          end
          core.annotations = spans unless spans.empty?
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
          blocks = collect_paragraphs(core).map.with_index do |paragraph, index|
            text = paragraph.content.to_s
            text = paragraph.flat_text if text.empty?
            Model::TextBlock.new(
              section_index: 0,
              block_index_in_section: index,
              text: text,
              display: text,
              source: text,
              line_start: paragraph.source_line,
              line_end: paragraph.source_line
            )
          end

          metadata = core.attributes
          metadata = nil unless metadata.is_a?(CoreModel::Metadata)
          date = nil
          if metadata && (metadata['cham-dynasty'] || metadata['cham-era'])
            date = Model::Date.new(
              dynasty: metadata['cham-dynasty'], era: metadata['cham-era']
            )
          end

          Model::Document.new(
            frontmatter: Model::Frontmatter.new(
              type: 'primary', id: core.id, title: core.title,
              title_en: metadata && metadata['cham-title-en'],
              genre: metadata && metadata['cham-genre'],
              date: date
            ),
            text_blocks: blocks,
            markers: [],
            text_sections: [],
            sections: transform_annotations(core),
            representation: 'markdown'
          )
        end

        private

        def collect_paragraphs(node, acc = [])
          return acc unless node.is_a?(Ceradoc::CoreModel::Base)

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
              era_year: first.era_year, iso: first.iso, nature: first.nature
            )
            entries = group.map do |span|
              Model::AnnotationEntry.new(
                target: parse_target(span),
                kind: span.kind,
                params: Array(span.params).map { |p| Model::AnnotationParam.new(key: p.key, value: p.value) },
                headword: span.headword,
                value: span.value
              )
            end
            Model::AnnotationSection.new(name: name || '注釋', meta: meta, entries: entries)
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
