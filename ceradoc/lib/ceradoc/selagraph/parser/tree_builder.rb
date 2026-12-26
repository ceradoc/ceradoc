# frozen_string_literal: true

module Ceradoc
  module Selagraph
    class Parser
      # Assembles the flat block-layer capture into the typed model tree.
      #
      # Three responsibilities the grammar deliberately leaves to a pass over
      # the capture, because each is positional rather than lexical:
      #
      # * section nesting — a heading's level decides its parent;
      # * block headers — a run of `[[anchor]]` / `[attribute]` / `.Title`
      #   lines belongs to the block that follows it;
      # * attribute blocks — the `key: value` run directly under a heading is
      #   that section's attribute block (its `type:` is the semantic type),
      #   and inside a terms section every field line of a `~~~` child is a
      #   term field.
      class TreeBuilder
        def initialize(parser)
          @parser = parser
          @stack = []
          @root = []
          @pending = { anchors: [], block_attributes: [], title: nil }
          @attribute_target = nil
        end

        def build(nodes)
          @stack = [[-1, Container.new(@root)]]
          Array(nodes).each { |node| dispatch(node) }
          promote_terms(@root)
          @root
        end

        private

        def dispatch(node)
          # A capture-free match (a blank line inside a `~~~~` body) reaches
          # here as a bare Slice; there is nothing to build from it.
          return unless node.is_a?(Hash)

          kind = node.keys.first
          body = node[kind]
          case kind
          when :blank_line then nil
          when :anchor then @pending[:anchors] << text(body)
          when :block_attribute then @pending[:block_attributes] << text(body)
          when :block_title then @pending[:title] = text(body)
          when :heading, :document_title then open_section(body, kind == :document_title)
          when :attribute then add_attribute(body)
          when :typed_block then add_typed_block(body)
          else
            @attribute_target = nil
            add_block(build_block(kind, body))
          end
        end

        # ---- sections ----

        def open_section(body, document_title)
          level = document_title ? 0 : text_of(body, :level).length
          @stack.pop while @stack.last[0] >= level
          section = Model::Section.new(level: level, blocks: [])
          section.title = text_of(body, :title)
          section.title_inlines = @parser.parse_inlines(section.title) if section.title
          attach_header(section)
          add_block(section)
          @stack << [level, Container.new(section)]
          @attribute_target = section
          section
        end

        def attach_header(node)
          node.anchors = @pending[:anchors].dup
          node.block_attributes = @pending[:block_attributes].dup
          node.title ||= @pending[:title]
          # The key/value atom classes (Attribute, NamedValue) are the
          # declaration entries themselves and carry no declarations.
          node.declarations = declarations_of(node.block_attributes) if node.attribute_exist?(:declarations)
          @pending = { anchors: [], block_attributes: [], title: nil }
        end

        # The declarations of the block attribute lines that precede a
        # block, read off the verbatim lines so the model carries both the
        # spelling and the data. An AsciiDoc-inherited attribute line
        # contributes none.
        def declarations_of(texts)
          Array(texts).flat_map { |text| DeclarationList.declarations(text) }
                      .map { |key, value| Model::Attribute.new(key: key, value: value) }
        end

        # ---- attribute lines ----

        def add_attribute(body)
          attribute = Model::Attribute.new(key: text_of(body, :key), value: text_of(body, :value))
          if @attribute_target
            @attribute_target.attributes = Array(@attribute_target.attributes) + [attribute]
          else
            add_block(attribute)
          end
        end

        # ---- blocks ----

        def build_block(kind, body)
          case kind
          when :preamble then Model::Preamble.new(directive: text_of(body, :name))
          when :mode_directive then Model::ModeDirective.new(mode: text_of(body, :mode))
          when :module_declaration then build_module_declaration(body)
          when :rule_declaration then build_rule_declaration(body)
          when :assert_statement then build_assert_statement(body)
          when :module_import then Model::ModuleImport.new(name: text_of(body, :module))
          when :brace_block then build_brace_block(body)
          when :assignment
            Model::Assignment.new(name: text_of(body, :name), expression: text_of(body, :expression))
          when :review_annotation
            Model::ReviewAnnotation.new(arguments: build_arguments(body), body: build_statements(body))
          when :term then build_term_constructor(body)
          when :method_call
            Model::MethodCall.new(path: text_of(body, :path), arguments: build_arguments(body),
                                  close: text_of(body, :close), body: build_statements(body))
          when :document_attribute
            Model::DocumentAttribute.new(key: text_of(body, :key), value: text_of(body, :value))
          when :comment then Model::CommentLine.new(text: text(body).strip)
          when :comment_block then Model::CommentBlock.new(lines: lines_of(body, :lines))
          when :admonition
            text = text_of(body, :text)
            Model::Admonition.new(admonition_type: text_of(body, :admonition_type), text: text,
                                  inlines: @parser.parse_inlines(text))
          when :image
            Model::Image.new(target: text_of(body, :target), attributes: text_of(body, :attributes))
          when :delimited_block
            Model::DelimitedBlock.new(delimiter: text_of(body, :delimiter), lines: lines_of(body, :lines))
          when :tilde_block
            # A `~~~~` body is markup, so it gets the same block-header
            # treatment (a `.Title` line in front of an image) as the
            # document body: a sub-builder runs the identical dispatch.
            # tilde_block_line wraps each parsed body block in a `block`
            # capture, which the unwrap removes first.
            Model::DelimitedBlock.new(
              delimiter: text_of(body, :delimiter),
              blocks: self.class.new(@parser).build(
                Array(body[:content]).map { |node| node[:block] || node }
              )
            )
          when :table then build_table(body)
          when :list then build_list(body)
          when :entries then build_bibliography(body)
          when :definition
            text = text_of(body, :definition)
            Model::Definition.new(term: text_of(body, :term), definition: text,
                                  inlines: @parser.parse_inlines(text))
          when :paragraph
            lines = Array(body[:lines]).map { |line| text(line) }
            joined = lines.join("\n")
            Model::Paragraph.new(lines: lines, inlines: @parser.parse_inlines(joined))
          else
            raise ArgumentError, "Unknown Selagraph block capture: #{kind}"
          end
        end

        def build_brace_block(body)
          name = text_of(body, :name)
          entries = build_config_tree(Array(body[:entries]))
          if name == 'meta' || name.end_with?('.meta')
            Model::MetadataBlock.new(namespace: name == 'meta' ? nil : name.delete_suffix('.meta'),
                                     entries: entries)
          else
            Model::ModuleConfig.new(module_name: name, entries: entries)
          end
        end

        # ---- interpretive layer ----

        # `module iso-standard { type …; meta …; fn … }` — the vocabulary a
        # document authors in Selagraph itself.
        def build_module_declaration(body)
          types = []
          metas = []
          functions = []
          Array(body[:members]).each do |node|
            raw = node.is_a?(Hash) ? node[:member] : nil
            next if raw.nil?

            types << build_type_declaration(raw[:type_declaration]) if raw[:type_declaration]
            metas << build_meta_declaration(raw[:meta_declaration]) if raw[:meta_declaration]
            functions << build_function_declaration(raw[:fn_declaration]) if raw[:fn_declaration]
          end
          Model::ModuleDeclaration.new(name: text_of(body, :name), types: types,
                                       metas: metas, functions: functions)
        end

        def build_type_declaration(raw)
          properties = properties_of(text_of(raw, :body))
          Model::TypeDeclaration.new(
            name: text_of(raw, :name),
            extends: text_of(raw, :parent),
            requires: split_list(properties['requires']),
            allows: split_list(properties['allows']),
            title_mode: properties['title']
          )
        end

        def build_meta_declaration(raw)
          fields = property_parts(text_of(raw, :body)).filter_map do |part|
            name, type = part.split(':', 2)
            next if name.nil? || type.nil?

            Model::MetaField.new(name: name.strip, type: type.strip)
          end
          Model::MetaDeclaration.new(name: text_of(raw, :name), fields: fields)
        end

        def build_function_declaration(raw)
          params = Array(raw[:params]).filter_map do |node|
            param = node[:param]
            next nil if param.nil?

            Model::FunctionParameter.new(name: text_of(param, :name), type: text_of(param, :type))
          end
          Model::FunctionDeclaration.new(name: text_of(raw, :name), params: params,
                                         result: text_of(raw, :result))
        end

        def build_rule_declaration(body)
          lines = Array(body[:statements]).filter_map do |node|
            raw = node.is_a?(Hash) ? node[:statement] : nil
            raw && text_of(raw, :expression)
          end
          Model::RuleDeclaration.new(
            name: text_of(body, :name),
            depth: text_of(body, :depth),
            expressions: lines.filter_map { |line| @parser.parse_expression(line) },
            source: lines.join("\n")
          )
        end

        def build_assert_statement(body)
          source = text_of(body, :expression)
          Model::AssertStatement.new(expression: @parser.parse_expression(source), source: source)
        end

        # A declaration's property list: `requires: title, allows: [paragraph,
        # list]` (commas or newlines separate properties; a comma inside
        # brackets belongs to the value).
        def properties_of(body)
          property_parts(body).each_with_object({}) do |part, properties|
            key, value = part.split(':', 2)
            next if key.nil? || value.nil?

            properties[key.strip] = value.strip
          end
        end

        def property_parts(body)
          parts = []
          depth = 0
          current = +''
          body.to_s.each_char do |character|
            if ['[', '('].include?(character)
              depth += 1
              current << character
            elsif [']', ')'].include?(character)
              depth -= 1
              current << character
            elsif [',', "\n"].include?(character) && depth.zero?
              parts << current
              current = +''
            else
              current << character
            end
          end
          parts << current
          parts.map(&:strip).reject(&:empty?)
        end

        # Nest brace-block entries. Two spellings mean the same nesting in the
        # corpus — `key { … }` (recursed through its own capture) and `key:`
        # followed by a more-indented run (nested here by the captured
        # indent) — and both produce the same entry tree.
        def build_config_tree(raw_entries)
          roots = []
          stack = [[-1, nil]]
          Array(raw_entries).each do |node|
            raw = node.is_a?(Hash) ? node[:entry] : nil
            next if raw.nil?

            depth = indent_width(raw)
            entry = Model::ConfigEntry.new(key: text_of(raw, :key), value: text_of(raw, :value),
                                           entries: build_config_tree(Array(raw[:entries])))
            stack.pop while stack.last[0] >= depth
            parent = stack.last[1]
            if parent
              parent.entries = Array(parent.entries) + [entry]
            else
              roots << entry
            end
            stack << [depth, entry]
          end
          roots
        end

        def indent_width(raw)
          raw[:indent].is_a?(Parsanol::Slice) ? raw[:indent].length : 0
        end

        def build_arguments(body)
          Array(body[:arguments]).filter_map do |node|
            raw = node[:argument]
            next nil if raw.nil?

            Model::Argument.new(name: text_of(raw, :name), value: text_of(raw, :value),
                                body: build_statements(raw))
          end
        end

        # A `{ … }` body: consecutive text statements are one prose run, and a
        # blank line breaks the run into paragraphs.
        def build_statements(body)
          out = []
          Array(body[:body]).each do |node|
            unless node.is_a?(Hash) && node.key?(:statement)
              out << nil
              next
            end
            built = build_statement(node[:statement])
            next unless built

            if built.is_a?(Model::Text) && out.last.is_a?(Model::Paragraph)
              out.last.lines << built.text
            elsif built.is_a?(Model::Text)
              out << Model::Paragraph.new(lines: [built.text])
            else
              out << built
            end
          end
          out.compact.each do |node|
            node.inlines = @parser.parse_inlines(node.text) if node.is_a?(Model::Paragraph)
          end
          out.compact
        end

        def build_statement(raw)
          return nil if raw.nil?

          if raw[:assignment]
            Model::Assignment.new(name: text_of(raw[:assignment], :name),
                                  expression: text_of(raw[:assignment], :expression))
          elsif raw[:method_call]
            build_block(:method_call, raw[:method_call])
          elsif raw[:term]
            build_term_constructor(raw[:term])
          elsif raw.key?(:text)
            Model::Text.new(text: text(raw[:text]))
          end
        end

        def build_term_constructor(body)
          arguments = Array(body[:arguments]).filter_map { |node| node[:argument] }
          fields = argument_hash(arguments)
          Model::Term.new(
            module_name: text_of(body, :module),
            anchor: fields['anchor'],
            text: fields['term'],
            alternatives: split_list(fields['alt']),
            deprecated: fields['deprecated'],
            domain: fields['domain'],
            definition: fields['definition'],
            example: fields['example'],
            language: fields['language'],
            source: term_source(fields),
            fields: arguments.filter_map do |raw|
              name = text_of(raw, :name)
              name && Model::NamedValue.new(name: name, value: text_of(raw, :value))
            end
          )
        end

        # `source { document = iso7301.section(3.1) }` — the source is the
        # nested block's `document` assignment.
        def term_source(fields)
          source = fields['source_body']
          return fields['source'] if source.nil?

          assignment = Array(source).find { |node| node.is_a?(Model::Assignment) && node.name == 'document' }
          assignment&.expression || fields['source']
        end

        def argument_hash(arguments)
          arguments.each_with_object({}) do |raw, map|
            name = text_of(raw, :name)
            next if name.nil?

            map[name] = text_of(raw, :value)
            map["#{name}_body"] = build_statements(raw) if raw.key?(:body)
          end
        end

        def split_list(value)
          items = value.to_s.delete_prefix('[').delete_suffix(']').split(',')
          items.map(&:strip).reject(&:empty?)
        end

        # `rows` holds one item per repetition of the row loop, and a `//`
        # note between rows is its own `comment` item rather than part of the
        # row item (grammar comment at `table_rows`). The table model carries
        # rows only, so those items are skipped here — and because the note
        # never shares an item with the row that follows it, that row is
        # still there to keep (ceradoc/ceradoc-ruby#669).
        def build_table(body)
          rows = Array(body[:rows]).filter_map do |node|
            raw = node[:row]
            next nil if raw.nil?

            cells = Array(raw[:cells]).filter_map do |cell_node|
              cell = cell_node[:cell]
              next nil if cell.nil?

              cell_text = cell_text_of(cell).strip
              Model::TableCell.new(format: text_of(cell, :cell_format), text: cell_text,
                                   inlines: @parser.parse_inlines(cell_text))
            end
            Model::TableRow.new(cells: cells)
          end
          Model::Table.new(rows: rows)
        end

        # A cell's content is captured once per line: the grammar splits
        # lines at the `+` hard-break rule but leaves the break itself out
        # of the capture. Rebuild the cell text with the `+\n` spelling
        # between lines so a hard break survives into the model and back
        # out through the serializer.
        def cell_text_of(cell)
          content = cell.is_a?(Hash) ? cell[:text] : nil
          parts = content.is_a?(Array) ? content : [content]
          parts.map { |part| text(part) }.join("+\n")
        end

        def build_list(body)
          inner = body[:list] || body
          kind = inner.keys.first
          items = Array(inner[kind])
          Model::List.new(ordered: kind == :ordered, items: items.filter_map do |node|
            raw = node[:item]
            next nil if raw.nil?

            lines = [text_of(raw, :text)] + Array(raw[:continuation]).map { |line| text(line) }
            joined = lines.join("\n")
            Model::ListItem.new(marker: text_of(raw, :marker), lines: lines,
                                inlines: @parser.parse_inlines(joined))
          end)
        end

        def build_bibliography(entries)
          # The `bibliography` rule captures its entry run directly as
          # `entries`, so the node kind IS the capture name and the body is
          # the run itself.
          Model::Bibliography.new(entries: Array(entries).filter_map do |node|
            raw = node.is_a?(Hash) ? node[:bibliography_entry] : nil
            next nil if raw.nil?

            text = text_of(raw, :ref_text)
            Model::BibliographyEntry.new(anchor_name: text_of(raw, :anchor_name),
                                         document_id: text_of(raw, :document_id), ref_text: text,
                                         inlines: @parser.parse_inlines(text))
          end)
        end

        # ---- tree placement ----

        def add_block(node)
          return unless node

          attach_header(node) unless node.is_a?(Model::Section)
          promote_fields(node)
          @stack.last[1].append(node)
        end

        # A typed block: the declaration list that types it is the block
        # attribute line of the fence that follows, so it is queued exactly
        # like any other block header and the fence is built as a
        # `~~~~`-delimited block whose body is markup.
        def add_typed_block(body)
          declaration = body[:declaration_list]
          @pending[:block_attributes] << text(declaration) if declaration
          @attribute_target = nil
          add_block(build_block(:tilde_block, body[:tilde_block]))
        end

        # The field lines at the head of a typed block fill its type's
        # slots, exactly as a term's field lines fill the term's, so they
        # are the block's fields and not content. A block with no `type:`
        # declaration is untyped and keeps the lines as content.
        def promote_fields(node)
          return unless node.is_a?(Model::DelimitedBlock)
          return if node.semantic_type.nil?

          blocks = Array(node.blocks).dup
          fields = []
          while blocks.first.is_a?(Model::Attribute)
            attribute = blocks.shift
            fields << Model::NamedValue.new(name: attribute.key, value: attribute.value)
          end
          return if fields.empty?

          node.fields = fields
          node.blocks = blocks
        end

        # A `~~~` child of a terms section is a term. The parent's *declared*
        # semantic type decides, so the same heading stays a sub-section
        # everywhere else. Runs after the tree is built because a term's
        # fields are the attribute lines of its own body.
        def promote_terms(nodes)
          Array(nodes).each do |node|
            next unless node.is_a?(Model::Section)

            node.blocks = Array(node.blocks).map do |child|
              if terms_section?(node) && child.is_a?(Model::Section) &&
                 child.level == node.level.to_i + 1
                build_term_from_section(child)
              else
                child
              end
            end
            promote_terms(node.blocks)
          end
        end

        def terms_section?(section)
          section.semantic_type.to_s.end_with?(Parser::TERMS_TYPE_SUFFIX)
        end

        def build_term_from_section(section)
          # Every attribute line of the heading's block is a term field,
          # whether it landed in the section's attribute block (the run
          # directly under the heading) or in its body (a `source:` after the
          # definition paragraph).
          fields = {}
          Array(section.attributes).each { |attribute| fields[attribute.key] = attribute.value }
          body = Array(section.blocks).reject do |child|
            next false unless child.is_a?(Model::Attribute)

            fields[child.key] = child.value
            true
          end
          Model::Term.new(
            anchor: fields['r'] || Array(section.anchors).first,
            text: section.title,
            alternatives: split_list(fields['alt']),
            deprecated: fields['deprecated'],
            domain: fields['domain'],
            definition: fields['def'],
            example: fields['example'],
            language: fields['language'],
            source: fields['source'],
            fields: fields.map { |key, value| Model::NamedValue.new(name: key, value: value) },
            body: body
          )
        end

        # ---- raw-tree helpers ----

        def text(node)
          case node
          when nil then ''
          when Parsanol::Slice, String then node.to_s
          when Hash
            return text(node.values.first) if node.size == 1

            node.values.filter_map { |value| text(value) }.join
          when Array then node.map { |value| text(value) }.join
          else
            raise ArgumentError, "Unexpected Selagraph capture node: #{node.class}"
          end
        end

        def text_of(node, key)
          return nil unless node.is_a?(Hash) && node.key?(key)

          value = text(node[key])
          value.empty? ? nil : value
        end

        def lines_of(node, key)
          Array(node[key]).map { |line| text(line) }
        end

        # A writable view of either the document root array or a section's
        # blocks, so placement needs no type switch at the call site.
        class Container
          attr_reader :owner

          def initialize(owner)
            @owner = owner
          end

          def append(node)
            if @owner.is_a?(Model::Section)
              @owner.blocks = Array(@owner.blocks) + [node]
            elsif @owner.is_a?(Array)
              @owner << node
            else
              raise ArgumentError, "Unsupported container: #{@owner.class}"
            end
          end
        end
      end
    end
  end
end
