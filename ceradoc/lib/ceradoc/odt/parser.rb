# frozen_string_literal: true

require 'rexml/document'

module Ceradoc
  module Odt
    # ODT package (ZIP/XML) parser producing the typed Odt::Model::Document.
    # Emits typed diagnostics for unsupported styles and encrypted/malformed
    # input; never writes source files.
    class Parser
      SUPPORTED_MIMETYPE = 'application/vnd.oasis.opendocument.text'

      attr_reader :diagnostics

      def initialize(diagnostics: nil)
        @diagnostics = diagnostics || []
        @styles = {}
        @list_styles = {}
        @unknown_styles = {}
      end

      def parse(bytes)
        @package = Package.new(bytes)
        raise ParseError, 'encrypted ODT package' if @package.encrypted?

        check_mimetype
        content = @package.read('content.xml')
        raise ParseError, 'ODT package missing content.xml' if content.nil? || content.empty?

        content_doc = parse_xml(content, 'content.xml')
        collect_styles(content_doc)
        styles_xml = @package.read('styles.xml')
        collect_styles(parse_xml(styles_xml, 'styles.xml')) if styles_xml && !styles_xml.empty?
        metadata = parse_metadata

        Model::Document.new(
          metadata: metadata,
          styles: @styles.values,
          blocks: parse_text_container(find_text(content_doc))
        )
      rescue Package::PasswordError => e
        raise ParseError, "encrypted ODT package: #{e.message}"
      rescue Package::FormatError => e
        raise ParseError, "malformed ODT package: #{e.message}"
      end

      private

      def parse_xml(text, label)
        REXML::Document.new(text)
      rescue REXML::ParseException => e
        raise ParseError, "malformed ODT XML in #{label}: #{e.message}"
      end

      def check_mimetype
        mimetype = @package.read('mimetype')
        if mimetype.nil? || mimetype.strip.empty?
          add_diagnostic('ODT001', 'ODT package missing mimetype entry')
        elsif mimetype.strip != SUPPORTED_MIMETYPE
          add_diagnostic('ODT001', "unexpected ODT mimetype #{mimetype.strip.inspect}")
        end
      end

      def add_diagnostic(code, message, severity: 'warning')
        @diagnostics << Ceradoc::Lint::Diagnostic.new(
          code: code, anchor: 'odt', severity: severity, message: message
        )
      end

      def attribute_value(element, local)
        element.attributes.each_attribute do |attribute|
          return attribute.value if attribute.name.to_s == local
        end
        nil
      end

      def integer_attribute_value(element, local)
        value = attribute_value(element, local)
        value.nil? || value.to_s.empty? ? nil : value.to_i
      end

      def find_first(element, local)
        return element if element.name.to_s == local

        element.elements.each do |child|
          found = find_first(child, local)
          return found if found
        end
        nil
      end

      def find_text(document)
        root = document.root
        root ? find_first(root, 'text') : nil
      end

      def collect_styles(document)
        root = document.root
        return unless root

        each_element(root) do |element|
          case element.name.to_s
          when 'style'
            collect_style(element)
          when 'list-style'
            name = attribute_value(element, 'name')
            ordered = element.elements.any? { |child| child.name.to_s == 'list-level-style-number' }
            @list_styles[name] = ordered if name
          end
        end
      end

      def each_element(element, &)
        element.elements.each do |child|
          yield child
          each_element(child, &)
        end
      end

      def collect_style(element)
        name = attribute_value(element, 'name')
        return unless name

        props = element.elements.find { |child| child.name.to_s == 'text-properties' }
        @styles[name] = Model::Style.new(
          name: name,
          family: attribute_value(element, 'family'),
          bold: props && %w[bold 700 800 900].include?(attribute_value(props, 'font-weight')),
          italic: props && attribute_value(props, 'font-style') == 'italic',
          underline: props && !%w[none].include?(attribute_value(props, 'text-underline-style').to_s),
          monospace: props && attribute_value(props, 'font-family').to_s.match?(/mono|courier/i)
        )
      end

      def style_for(name)
        return nil if name.nil? || name.to_s.empty?

        style = @styles[name]
        return style if style

        unless @unknown_styles[name]
          @unknown_styles[name] = true
          add_diagnostic('ODT003', "unsupported ODT style #{name.inspect}")
        end
        nil
      end

      def parse_metadata
        xml = @package.read('meta.xml')
        return Model::Metadata.new if xml.nil? || xml.empty?

        document = parse_xml(xml, 'meta.xml')
        root = document.root
        return Model::Metadata.new unless root

        values = {}
        keywords = []
        each_element(root) do |element|
          case element.name.to_s
          when 'title' then values[:title] ||= element_text(element)
          when 'creator', 'initial-creator' then values[:creator] ||= element_text(element)
          when 'description' then values[:description] ||= element_text(element)
          when 'language' then values[:language] ||= element_text(element)
          when 'date' then values[:date] ||= element_text(element)
          when 'subject' then values[:subject] ||= element_text(element)
          when 'keyword' then keywords << element_text(element)
          end
        end
        values[:keywords] = keywords
        Model::Metadata.new(values)
      end

      def element_text(element)
        element.texts.map(&:value).join
      end

      def parse_text_container(container)
        return [] unless container

        blocks = []
        container.elements.each do |element|
          case element.name.to_s
          when 'h' then blocks << parse_paragraph(element, type: 'heading')
          when 'p' then blocks << parse_paragraph(element)
          when 'list' then blocks << parse_list(element)
          when 'table' then blocks << parse_table(element)
          when 'section' then blocks.concat(parse_text_container(element))
          end
        end
        blocks
      end

      def parse_paragraph(element, type: 'paragraph')
        inlines = parse_inlines(element)
        style_name = attribute_value(element, 'style-name')
        style = style_for(style_name)
        inlines = apply_style(style, inlines) if style
        Model::Block.new(
          type: type,
          level: integer_attribute_value(element, 'outline-level'),
          content: inline_text(inlines),
          style: style_name,
          inlines: inlines
        )
      end

      def parse_list(element)
        list_style = attribute_value(element, 'style-name')
        ordered = @list_styles.fetch(list_style, false)
        items = []
        element.elements.each do |child|
          next unless %w[list-item list-header].include?(child.name.to_s)

          blocks = []
          child.elements.each do |part|
            case part.name.to_s
            when 'h', 'p' then blocks << parse_paragraph(part)
            when 'list' then blocks << parse_list(part)
            end
          end
          items << Model::Block.new(type: 'list_item', blocks: blocks,
                                    content: blocks.map(&:content).join)
        end
        Model::Block.new(
          type: 'list',
          list_style: ordered ? 'ordered' : 'unordered',
          style: list_style,
          items: items
        )
      end

      def parse_table(element)
        rows = []
        element.elements.each do |child|
          case child.name.to_s
          when 'table-row'
            rows << parse_row(child, header: false)
          when 'table-header-rows'
            child.elements.each do |row|
              rows << parse_row(row, header: true) if row.name.to_s == 'table-row'
            end
          end
        end
        Model::Block.new(type: 'table', rows: rows)
      end

      def parse_row(element, header:)
        cells = []
        element.elements.each do |child|
          next unless %w[table-cell covered-table-cell].include?(child.name.to_s)

          cells << Model::TableCell.new(
            blocks: parse_text_container(child),
            header: header,
            colspan: integer_attribute_value(child, 'number-columns-spanned'),
            rowspan: integer_attribute_value(child, 'number-rows-spanned')
          )
        end
        Model::TableRow.new(cells: cells, header: header)
      end

      def parse_inlines(element)
        inlines = []
        element.children.each do |child|
          if child.is_a?(REXML::Text)
            inlines << Model::Inline.new(type: 'text', content: child.value) unless child.value.empty?
          elsif child.is_a?(REXML::Element)
            inlines.concat(parse_inline_element(child))
          end
        end
        inlines
      end

      def parse_inline_element(element)
        case element.name.to_s
        when 'span'
          style = style_for(attribute_value(element, 'style-name'))
          content = parse_inlines(element)
          style ? apply_style(style, content) : content
        when 'a'
          [Model::Inline.new(type: 'link', target: attribute_value(element, 'href'),
                             children: parse_inlines(element))]
        when 'line-break'
          [Model::Inline.new(type: 'linebreak')]
        when 's'
          [Model::Inline.new(type: 'text', content: ' ' * (integer_attribute_value(element, 'c') || 1))]
        when 'tab'
          [Model::Inline.new(type: 'text', content: "\t")]
        when 'note'
          [parse_note(element)]
        when 'frame'
          image = element.elements.find { |child| child.name.to_s == 'image' }
          image ? [image_inline(image)] : []
        when 'image'
          [image_inline(element)]
        else
          []
        end
      end

      def image_inline(element)
        Model::Inline.new(type: 'image', target: attribute_value(element, 'href'),
                          content: attribute_value(element, 'href'))
      end

      def parse_note(element)
        body = element.elements.find { |child| child.name.to_s == 'note-body' }
        children = []
        body&.elements&.each do |paragraph|
          children.concat(parse_inlines(paragraph)) if paragraph.name.to_s == 'p'
        end
        Model::Inline.new(type: 'footnote', children: children,
                          content: inline_text(children))
      end

      def apply_style(style, inlines)
        %w[monospace underline italic bold].each do |kind|
          next unless style.public_send(kind)

          inlines = [Model::Inline.new(type: kind, children: inlines)]
        end
        inlines
      end

      def inline_text(inlines)
        Array(inlines).map do |inline|
          case inline.type
          when 'text' then inline.content.to_s
          when 'linebreak' then "\n"
          when 'image' then inline.content.to_s
          else
            children = inline_text(inline.children)
            children.empty? ? inline.content.to_s : children
          end
        end.join
      end
    end
  end
end
