# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Transform
      # Transforms CoreModel to AsciiDoc models
      class FromCoreModel
        extend Transform::ListBuilding
        extend Transform::ReviewerBuilding
        extend Transform::VerbatimBuilding
        extend Transform::InlineBuilding

        @registered = false

        class << self
          def register!
            return if @registered

            Transform::FromCoreModelRegistrations.register_all!
            @registered = true
          end

          def transform(model)
            register!
            return model.map { |item| transform(item) } if model.is_a?(Array)
            return model unless model.is_a?(Ceradoc::CoreModel::Base)

            transformer = Registry.lookup(model.class)
            transformer ? transformer.call(model) : model
          end

          def transform_structural_element(element)
            case element
            when CoreModel::DocumentElement
              without_frontmatter, frontmatter = extract_frontmatter(Array(element.children))
              without_title_heading, title_text = extract_title_heading(without_frontmatter, element.title)

              header = if title_text
                         Ceradoc::AsciiDoc::Model::Header.new(
                           title: Ceradoc::AsciiDoc::Model::Title.new(
                             content: title_text,
                             level_int: 0
                           )
                         )
                       else
                         Ceradoc::AsciiDoc::Model::Header.new(title: '')
                       end

              Ceradoc::AsciiDoc::Model::Document.new(
                id: element.id,
                header: header,
                sections: flatten_children(without_title_heading),
                frontmatter: frontmatter,
                document_attributes: build_document_attributes(element)
              )
            when CoreModel::SectionElement
              Ceradoc::AsciiDoc::Model::Section.new(
                id: element.id,
                level: element.level,
                title: create_title(element.title, element.level),
                attribute_list: section_attribute_list(element),
                contents: flatten_children(element.children)
              )
            else
              Ceradoc::AsciiDoc::Model::Section.new(
                id: element.id,
                title: create_title(element.title, 1),
                contents: flatten_children(element.children)
              )
            end
          end

          # Rebuilds the block-header attribute list from the CoreModel
          # metadata: `style` as the first positional, then every other
          # entry as a named attribute (in metadata order), plus the
          # typed `lang` when present. Returns nil when the section
          # carried no attribute list.
          def section_attribute_list(element)
            meta = element.attributes
            entries = meta ? meta.entries.to_a : []
            lang = element.lang
            return nil if entries.empty? && lang.nil?

            list = Ceradoc::AsciiDoc::Model::AttributeList.new
            style = meta && meta['style']
            list.add_positional(style) if style
            entries.each do |entry|
              next if entry.key == 'style'

              list.add_named(entry.key, entry.value)
            end
            list.add_named('lang', lang) if lang
            list
          end

          # Transforms each CoreModel child and flattens one level so a
          # transform that returns multiple siblings (e.g. a source block
          # followed by its re-expanded callout paragraphs) stays in
          # document order.
          def flatten_children(children)
            Array(children).flat_map { |child| flatten_one(transform(child)) }
          end

          def flatten_one(result)
            result.is_a?(Array) ? result : [result]
          end

          # CoreModel document attributes (MetadataEntry key/value pairs)
          # ride back into the adoc model so serialization re-emits the
          # document attribute block (#52 corpus: ISO front matter).
          def build_document_attributes(element)
            entries = Array(element.attributes&.entries)
            return nil if entries.empty?

            Ceradoc::AsciiDoc::Model::DocumentAttributes.new(
              data: entries.map do |entry|
                Ceradoc::AsciiDoc::Model::Attribute.new(key: entry.key, value: entry.value.to_s)
              end
            )
          end

          def transform_block(block)
            content = block.renderable_content

            semantic = resolve_semantic_type(block)

            case semantic
            when :paragraph
              return Ceradoc::AsciiDoc::Model::Paragraph.new(
                id: block.id,
                content: create_text_elements(content)
              )
            when :comment
              return Ceradoc::AsciiDoc::Model::CommentBlock.new(
                text: safe_content_to_string(content)
              )
            end

            content_text = safe_content_to_string(content)
            result = build_verbatim_block(semantic, block, content_text)
            return result unless verbatim_with_callouts?(semantic, block)

            [result, *build_callout_paragraphs(block.callouts)]
          end

          # Re-expands typed Callouts back into the AsciiDoc `<N> text`
          # paragraph form so the round-trip is faithful.
          def build_callout_paragraphs(callouts)
            callouts.sort_by { |c| c.index || Float::INFINITY }.map do |callout|
              Ceradoc::AsciiDoc::Model::Paragraph.new(
                content: create_text_elements("<#{callout.index}> #{callout.content}")
              )
            end
          end

          def transform_table(table)
            rows = Array(table.rows).map do |row|
              columns = Array(row.cells).map do |cell|
                Ceradoc::AsciiDoc::Model::TableCell.new(
                  content: table_cell_content(cell),
                  colspan: cell.colspan,
                  rowspan: cell.rowspan,
                  halign: HALIGN_CHARS[cell.alignment],
                  valign: VALIGN_CHARS[cell.vertical_alignment],
                  style: cell.header ? 'h' : STYLE_CHARS[cell.style]
                )
              end
              Ceradoc::AsciiDoc::Model::TableRow.new(
                columns: columns,
                header: row.header == true
              )
            end

            Ceradoc::AsciiDoc::Model::Table.new(
              id: table.id,
              title: table.title,
              rows: rows
            )
          end

          # CoreModel alignment words → the AsciiDoc cell-spec characters
          # (`^` center, etc.), the inverse of TableCell#horizontal_alignment.
          HALIGN_CHARS = { 'left' => '<', 'center' => '^', 'right' => '>' }.freeze
          VALIGN_CHARS = { 'top' => '<', 'middle' => '^', 'bottom' => '>' }.freeze
          # CoreModel style words (TableCell#style_name) → the AsciiDoc
          # cell-style characters; `a` (asciidoc-content) cells must keep
          # their style or the row's cells rejoin on one line and lose
          # block structure.
          STYLE_CHARS = {
            'default' => 'd', 'strong' => 's', 'emphasis' => 'e',
            'monospace' => 'm', 'asciidoc' => 'a', 'literal' => 'l',
            'verse' => 'v'
          }.freeze

          # Lists nested inside list items carry depth markers so
          # AsciiDoc reads them as nested rather than sibling lists —
          # without this, item children other than text were dropped
          # entirely (#68 territory). Nested lists keep their own
          # marker type one level deeper.
          def transform_list_item(item)
            Ceradoc::AsciiDoc::Model::List::Item.new(
              content: inline_text(item),
              marker: item.marker
            )
          end

          def transform_term(term)
            Ceradoc::AsciiDoc::Model::Term.new(
              term: term.text,
              type: term.type&.to_s || 'preferred',
              lang: term.lang || 'en'
            )
          end

          def transform_annotation(annotation)
            type = annotation.annotation_type.to_s.upcase
            children = Array(annotation.children)
            if children.size > 1 || children.any? { |child| !child.is_a?(CoreModel::ParagraphBlock) }
              attrs = Ceradoc::AsciiDoc::Model::AttributeList.new.tap { |list| list.add_positional(type) }
              return Ceradoc::AsciiDoc::Model::Block::Example.new(
                id: annotation.id, title: annotation.title,
                lines: container_block_lines(annotation), attributes: attrs
              )
            end

            # Consecutive single-line admonitions need a blank line or
            # the grammar glues them into one annotation (#376).
            Ceradoc::AsciiDoc::Model::Admonition.new(
              type: type,
              content: create_text_elements(annotation.renderable_content),
              line_break: "\n\n"
            )
          end

          # Inline subtrees arrive through two carriers: `children` when
          # the source format parses straight into CoreModel (AsciiDoc,
          # docx), and `nested_elements` when a converter parks the
          # subtree there (HTML Markup; ceradoc/ceradoc#372). The writer
          # walks whichever carrier holds content so markup-wrapped text
          # is never dropped.
          def inline_subtree(inline)
            kids = Array(inline.children)
            return kids if kids.any?

            Array(inline.nested_elements)
          end

          # Nested inline structure lives in `children` (e.g. an
          # ItalicElement whose single child is a BoldElement) or, for
          # converters that park the subtree there, in `nested_elements`
          # (#372); `content` is only the flattened display string.
          # Convert the walked subtree through create_text_elements so
          # nesting survives - raw children (or content) handed to an
          # adoc model string-interpolate the Ruby object dump into the
          # output and drop the nested markup (#373).
          def converted_inline_content(inline)
            subtree = inline_subtree(inline)
            return inline.content.to_s if subtree.empty?

            create_text_elements(subtree)
          end

          # Content payload for inline serializers that accept either a
          # flat string or an array of inline models: the converted
          # subtree when present, else the flat content string.
          def inline_content_payload(inline)
            subtree = inline_subtree(inline)
            subtree.empty? ? inline.content : create_text_elements(subtree)
          end

          # String-typed inline models (underline text, link name,
          # footnote text, stem/passthrough content) interpolate their
          # attribute directly into the AsciiDoc output, so they receive
          # the children already serialized to markup instead of a model
          # array (#373).
          def converted_inline_markup(inline)
            content = converted_inline_content(inline)
            content.is_a?(Array) ? content.map(&:to_adoc).join : content
          end

          # Build an emphasis-style model from the converted subtree,
          # defaulting to the constrained marker - the constrained/
          # unconstrained distinction is not carried in CoreModel, and
          # constrained is the correct rendering for span-boundary
          # emphasis (#159).
          def inline_model(klass, inline, unconstrained: false)
            klass.new(content: inline_content_payload(inline),
                      unconstrained: unconstrained)
          end

          # `_*text*_` parses to Italic{Bold{text}}; Metanorma renders
          # same-span emphasis correctly only with italic innermost
          # (`*_text_*`, #159). When an italic's entire content is one
          # bold (or a bold's one italic), rebuild as Bold outer /
          # Italic inner, both constrained.
          def swap_emphasis_nesting(inline, unconstrained: false)
            children = inline_subtree(inline)
            return nil unless children.size == 1

            only = children.first
            return nil unless only.is_a?(CoreModel::InlineElement)

            inner_kids = inline_subtree(only)
            return nil unless inner_kids.empty? || inner_kids.all? do |kid|
                                kid.is_a?(CoreModel::TextContent) || kid.is_a?(CoreModel::TextElement)
                              end

            outer_type = inline.resolve_format_type
            inner_type = only.resolve_format_type
            return nil unless %w[bold italic].include?(outer_type) && outer_type != inner_type &&
                              %w[bold italic].include?(inner_type)

            classes = {
              'bold' => Ceradoc::AsciiDoc::Model::Inline::Bold,
              'italic' => Ceradoc::AsciiDoc::Model::Inline::Italic
            }
            inner = classes[outer_type].new(
              content: inner_kids.empty? ? only.content.to_s : create_text_elements(inner_kids),
              unconstrained: false
            )
            classes[inner_type].new(content: inner, unconstrained: unconstrained)
          end

          # AsciiDoc constrained markers only reparse as emphasis when
          # the opening delimiter follows a boundary and the closing
          # one precedes one. CoreModel does not carry the constraint,
          # so derive it from the adjacent sibling text: an inline
          # touching a word character on either side must serialize
          # with the unconstrained form or the emphasis is lost on
          # reparse (mid-word bolding is common in Word documents).
          def unconstrained_flanks?(left, right)
            left_ok = left.nil? || left.match?(/\s/)
            right_ok = right.nil? || right.match?(/\s|[[:punct:]]/)
            !(left_ok && right_ok)
          end

          def sibling_edge(items, index, direction)
            item = items[index]
            text = case item
                   when Ceradoc::CoreModel::TextContent then item.text.to_s
                   when Ceradoc::CoreModel::InlineElement then item.content.to_s
                   when String then item
                   else return nil
                   end
            return nil if text.empty?

            direction == :last ? text[-1] : text[0]
          end

          def transform_inline(inline, siblings: nil, index: 0)
            left = siblings && index.positive? ? sibling_edge(siblings, index - 1, :last) : nil
            right = siblings ? sibling_edge(siblings, index + 1, :first) : nil
            # Honor the recorded marker spelling (#332); the flank walk is
            # only the fallback for constraint-less sources (e.g. docx).
            unconstrained = case inline.constraint
                            when 'unconstrained' then true
                            when 'constrained' then false
                            else unconstrained_flanks?(left, right)
                            end
            case inline.resolve_format_type
            when 'bold'
              inline_model(Ceradoc::AsciiDoc::Model::Inline::Bold, inline,
                           unconstrained: unconstrained)
            when 'italic'
              # #159: italic directly wrapping only bold (`_*text*_`)
              # re-serializes as Bold outer / Italic inner (`*_text_*`)
              # for correct Metanorma rendering.
              swap_emphasis_nesting(inline, unconstrained: unconstrained) ||
                inline_model(Ceradoc::AsciiDoc::Model::Inline::Italic, inline,
                             unconstrained: unconstrained)
            when 'monospace'
              Ceradoc::AsciiDoc::Model::Inline::Monospace.new(
                content: inline_content_payload(inline), unconstrained: unconstrained
              )
            when 'highlight'
              Ceradoc::AsciiDoc::Model::Inline::Highlight.new(
                content: inline_content_payload(inline), unconstrained: unconstrained
              )
            when 'strikethrough'
              Ceradoc::AsciiDoc::Model::Inline::Strikethrough.new(
                content: inline_content_payload(inline)
              )
            when 'subscript'
              Ceradoc::AsciiDoc::Model::Inline::Subscript.new(
                content: inline_content_payload(inline)
              )
            when 'superscript'
              Ceradoc::AsciiDoc::Model::Inline::Superscript.new(
                content: inline_content_payload(inline)
              )
            when 'underline'
              Ceradoc::AsciiDoc::Model::Inline::Underline.new(
                text: converted_inline_markup(inline)
              )
            when 'link'
              Ceradoc::AsciiDoc::Model::Inline::Link.new(
                path: inline.target,
                name: converted_inline_markup(inline)
              )
            when 'term'
              # Term macros (`alt:[x]`, `term:[x]`, `deprecated:[x]`) must
              # re-serialize as macros: plain text loses the element class
              # on re-parse (#376). The recorded spelling rides on the
              # instance format_type (ToCoreModel); 'alt' is the ISO
              # synonym macro and the fallback for constraint-less sources.
              spelling = inline.format_type.to_s
              spelling = 'alt' if spelling.empty?
              Ceradoc::AsciiDoc::Model::Term.new(term: inline.content.to_s, type: spelling)
            when 'xref'
              # A cross-reference label (`<<target,label>>`) is document
              # meaning: dropping it makes the re-parse use the target id
              # as the visible text (#376). Keep it as the xref arg; a
              # bare `<<target>>` (content == target) stays bare.
              label = inline.content.to_s
              args = label.empty? || label == inline.target.to_s ? nil : [label]
              Ceradoc::AsciiDoc::Model::Inline::CrossReference.new(href: inline.target, args: args)
            when 'footnote'
              Ceradoc::AsciiDoc::Model::Inline::Footnote.new(
                id: inline.target,
                text: converted_inline_markup(inline)
              )
            when 'stem'
              Ceradoc::AsciiDoc::Model::Inline::Stem.new(
                type: inline.stem_type || 'latexmath',
                content: converted_inline_markup(inline)
              )
            when 'raw_inline'
              Ceradoc::AsciiDoc::Model::Inline::Passthrough.new(
                content: converted_inline_markup(inline)
              )
            when 'hard_line_break'
              Ceradoc::AsciiDoc::Model::Inline::HardLineBreak.new
            when 'span'
              span_model(inline, unconstrained: unconstrained)
            else
              # Unhandled format: fall back to text, but keep any
              # nested inline subtree as markup instead of dropping it
              # (#372).
              Ceradoc::AsciiDoc::Model::TextElement.new(
                content: inline_content_payload(inline)
              )
            end
          end

          def transform_image(image)
            target_class = if image.inline
                             Ceradoc::AsciiDoc::Model::Image::InlineImage
                           else
                             Ceradoc::AsciiDoc::Model::Image::BlockImage
                           end
            target_class.new(**image_attributes(image))
          end

          def image_attributes(image)
            {
              src: image.src, alt: image.alt, title: image.title,
              caption: image.caption, width: image.width, height: image.height,
              link: image.link, role: image.role,
              line_break: image.inline ? '' : "\n"
            }
          end

          # Inline-faithful cell content (#376): markup inside a cell
          # (`code`, *bold*) must serialize as markup, not flat text —
          # the same contract as list-item lines. Plain cells keep the
          # flat string.
          def table_cell_content(cell)
            rc = cell.renderable_content
            if rc.is_a?(Array) && rc.any? { |item| !item.is_a?(CoreModel::TextContent) }
              create_text_elements(rc)
            else
              cell.flat_text
            end
          end

          def transform_bibliography(bib)
            entries = Array(bib.entries).map do |entry|
              transform_bibliography_entry(entry)
            end

            Ceradoc::AsciiDoc::Model::Bibliography.new(
              id: bib.id,
              title: bib.title,
              entries: entries
            )
          end

          def transform_bibliography_entry(entry)
            Ceradoc::AsciiDoc::Model::BibliographyEntry.new(
              anchor_name: entry.anchor_name,
              document_id: entry.document_id,
              ref_text: entry.ref_text
            )
          end

          def transform_footnote(footnote)
            Ceradoc::AsciiDoc::Model::Inline::Footnote.new(
              id: footnote.id,
              text: footnote.content.to_s
            )
          end

          def transform_footnote_reference(footnote_ref)
            Ceradoc::AsciiDoc::Model::Inline::Footnote.new(
              id: footnote_ref.id
            )
          end

          def transform_abbreviation(abbreviation)
            Ceradoc::AsciiDoc::Model::TextElement.new(
              content: abbreviation.term.to_s +
                       (abbreviation.definition ? " (#{abbreviation.definition})" : '')
            )
          end

          def transform_definition_list(definition_list, depth = 1)
            delimiter = ':' * (depth + 1)
            items = Array(definition_list.items).map do |item|
              transform_definition_item(item, depth)
            end
            list = Ceradoc::AsciiDoc::Model::List::Definition.new(title: definition_list.title, items: items)
            list.delimiter = delimiter
            list
          end

          def transform_definition_item(item, depth = 1)
            delimiter = ':' * (depth + 1)
            # Multi-term `<dt>`: one entry per string in `item.terms`.
            # Falls back to `[item.term]` for items populated via
            # legacy paths that only set the singular accessor.
            # Terms ride as plain strings — the parser-side
            # DefinitionItem carries terms as strings, and Model::Term
            # renders glossary/iterm syntax (`type:[term]`), not dlist
            # terms (#376).
            term_strings = terms_for(item)
            terms = term_strings.map(&:to_s)
            contents = Array(item.definitions).map do |defn|
              Ceradoc::AsciiDoc::Model::TextElement.new(content: defn.to_s)
            end
            di = Ceradoc::AsciiDoc::Model::List::DefinitionItem.new(
              terms: terms,
              contents: contents,
              delimiter: delimiter
            )
            di.nested << transform_definition_list(item.nested, depth + 1) if item.nested&.items&.any?
            di
          end

          # Source of truth for "the terms on this <dt>": the `terms`
          # collection when populated, else `[term]` for legacy callers.
          def terms_for(item)
            collection = item.terms if item.is_a?(Ceradoc::CoreModel::DefinitionItem)
            return Array(collection) unless collection.nil? || collection.empty?

            primary = item.term
            primary.to_s.empty? ? [] : [primary.to_s]
          end

          def transform_toc(_toc)
            Ceradoc::AsciiDoc::Model::TextElement.new(
              content: 'toc::[]'
            )
          end

          def transform_toc_entry(entry)
            Ceradoc::AsciiDoc::Model::TextElement.new(
              content: entry.title.to_s
            )
          end

          def transform_comment_line(comment)
            Ceradoc::AsciiDoc::Model::CommentLine.new(
              text: comment.text.to_s
            )
          end

          def transform_include(include)
            Ceradoc::AsciiDoc::Model::Include.new(
              path: include.target.to_s,
              attributes: build_include_attributes(include),
              line_break: include.line_break.to_s
            )
          end

          # The document-adoption directive (#397): same attribute
          # surface as include, its own model.
          def transform_embed(embed)
            Ceradoc::AsciiDoc::Model::Embed.new(
              path: embed.target.to_s,
              attributes: build_include_attributes(embed),
              line_break: embed.line_break.to_s
            )
          end

          # Public: shared with Transform::ListBuilding so list-item
          # lines rebuild inline-faithfully (markup + constraint), the
          # same path paragraphs take (#376).
          def create_text_elements(content)
            case content
            when Array
              content.each_with_index.map do |item, i|
                if item.is_a?(Ceradoc::CoreModel::InlineElement)
                  transform_inline(item, siblings: content, index: i)
                else
                  create_text_elements(item)
                end
              end
            when Ceradoc::CoreModel::InlineElement
              transform_inline(content)
            when Ceradoc::CoreModel::TextContent
              Ceradoc::AsciiDoc::Model::TextElement.new(content: content.text.to_s)
            when Ceradoc::CoreModel::Base
              transform(content)
            when Ceradoc::AsciiDoc::Model::Base
              content
            when Lutaml::Model::Serializable
              text = if content.is_a?(Ceradoc::AsciiDoc::Model::Base)
                       content.to_adoc
                     elsif content.class.attributes.key?(:text)
                       content.text.to_s
                     else
                       ''
                     end
              Ceradoc::AsciiDoc::Model::TextElement.new(content: text)
            when String
              Ceradoc::AsciiDoc::Model::TextElement.new(content: content)
            else
              text = content.is_a?(String) ? content : ''
              Ceradoc::AsciiDoc::Model::TextElement.new(content: text)
            end
          end

          private

          def build_include_attributes(include)
            list = Ceradoc::AsciiDoc::Model::AttributeList.new
            options = include.options
            return list if options.nil?

            add_tag_attribute(list, options)
            add_simple_attribute(list, 'lines', options.lines_spec)
            add_leveloffset_attribute(list, options)
            add_simple_attribute(list, 'indent', options.indent&.to_s)
            add_simple_attribute(list, 'encoding', options.file_encoding)
            list
          end

          def add_simple_attribute(list, name, value)
            return if value.nil? || value.to_s.empty?

            list.add_named(name, value.to_s)
          end

          def add_tag_attribute(list, options)
            if options.tags_wildcard
              list.add_named('tags', '*')
            elsif options.tags_inverted
              list.add_named('tags', '**')
            elsif options.tags.any?
              list.add_named('tags', options.tags.join(';'))
            end
          end

          def add_leveloffset_attribute(list, options)
            return if options.leveloffset.nil?

            list.add_named('leveloffset', options.leveloffset.to_s)
          end

          # If the first CoreModel child is a FrontmatterBlock, serialize
          # it to YAML text via Codec (single source of truth) and pop it
          # from the children list. Returns [remaining_children,
          # frontmatter_text].
          def extract_frontmatter(children)
            first = children.first
            return [children, nil] unless first.is_a?(CoreModel::FrontmatterBlock)

            yaml = CoreModel::FrontmatterBlock::Codec.to_yaml(first)
            [children.drop(1), yaml.nil? || yaml.empty? ? nil : yaml]
          end

          # Pull the level-0 HeaderElement (the document title) out of the
          # body so the AsciiDoc serializer can render it as `= Title`
          # via Model::Header instead of double-rendering it as a body
          # section. Returns [remaining_children, title_text]. Falls
          # back to +fallback_title+ when no HeaderElement is present
          # (preserves backward compatibility with callers that build
          # DocumentElement programmatically and put the title only on
          # DocumentElement#title rather than in the children list).
          def extract_title_heading(children, fallback_title)
            title_idx = children.index do |c|
              c.is_a?(CoreModel::HeaderElement) && c.level.to_i.zero?
            end
            return [children, fallback_title] unless title_idx

            heading = children[title_idx]
            title_text = heading.title || fallback_title
            remaining = children[0...title_idx] + children[(title_idx + 1)..]
            [remaining, title_text]
          end

          def resolve_semantic_type(block)
            semantic = block.resolve_semantic_type
            return semantic if semantic

            delim = block.delimiter_type
            return nil unless delim && !delim.empty?

            case delim
            when 'comment' then :comment
            when '[verse]' then :verse
            when '>' then :quote
            when "'''", '---', '___', '***' then :horizontal_rule
            else
              char = delim[0]
              DelimiterMapping::CHAR_TO_SEMANTIC[char] || nil
            end
          end

          def safe_content_to_string(content)
            case content
            when String
              content
            when Array
              content.map { |item| safe_content_to_string(item) }.join
            when Ceradoc::CoreModel::Base
              content.flat_text
            when Lutaml::Model::Serializable
              if content.is_a?(Ceradoc::AsciiDoc::Model::Base)
                content.to_adoc
              elsif content.class.attributes.key?(:text)
                content.text.to_s
              else
                ''
              end
            when nil
              ''
            else
              content.is_a?(String) ? content : ''
            end
          end

          def create_title(text, level)
            return nil if text.nil?

            Ceradoc::AsciiDoc::Model::Title.new(
              content: text,
              level_int: level || 1
            )
          end

          def build_attributes(block)
            attrs = {}
            attrs['language'] = block.language if block.language
            attrs
          end
        end

        def transform(model) = self.class.transform(model)
      end
    end
  end
end
