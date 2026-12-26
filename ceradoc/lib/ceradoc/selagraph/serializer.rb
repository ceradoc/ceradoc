# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Selagraph model -> Selagraph text.
    #
    # Takes the Selagraph MODEL, never CoreModel: turning CoreModel back into
    # Selagraph is {Transform::FromCoreModel}'s job, and the two concerns stay
    # separate. Unknown node classes raise ArgumentError — a missing serializer
    # must fail loudly rather than emit a Ruby object dump.
    class Serializer
      # The interpretive-layer nodes, whose source spellings live in
      # {#serialize_interpretive}.
      INTERPRETIVE_NODES = [Model::ModeDirective, Model::ModuleDeclaration,
                            Model::RuleDeclaration, Model::AssertStatement].freeze

      class << self
        def serialize(model)
          new.serialize(model)
        end
      end

      def serialize(model)
        case model
        when Model::Document then serialize_document(model)
        when Model::Base then serialize_node(model)
        else
          raise ArgumentError, "Cannot serialize #{model.class} as Selagraph"
        end
      end

      private

      def serialize_document(document)
        out = document.shebang ? "#!#{document.shebang.text}\n\n" : +''
        out << serialize_siblings(document.blocks)
        out
      end

      # Sibling blocks are separated by a blank line, which is how the corpus
      # writes them and what keeps a heading's attribute block unambiguous.
      def serialize_siblings(blocks)
        bodies = Array(blocks).map { |node| serialize_node(node).chomp }.reject(&:empty?)
        return '' if bodies.empty?

        "#{bodies.join("\n\n")}\n"
      end

      def serialize_node(node)
        body =
          case node
          when Model::Section then serialize_section(node)
          when Model::Paragraph then serialize_paragraph(node)
          when Model::Term then serialize_term(node)
          when Model::ReviewAnnotation then serialize_review(node)
          when Model::Admonition then serialize_admonition(node)
          when Model::CommentLine then "//#{node.text}"
          when Model::CommentBlock
            "////\n#{node.text}\n////"
          when Model::Image then "image::#{node.target}[#{node.attributes}]"
          when Model::Table then serialize_table(node)
          when Model::List then serialize_list(node)
          when Model::Bibliography then serialize_bibliography(node)
          when Model::Definition then serialize_definition(node)
          when Model::DelimitedBlock then serialize_delimited(node)
          when Model::Insertion then "<#{node.target}>"
          when Model::Interpolation then "{ #{node.path} }"
          when Model::ModuleImport then "use #{node.name}"
          when Model::Preamble then "`#{node.directive}"
          when *INTERPRETIVE_NODES then serialize_interpretive(node)
          when Model::Shebang then "#!#{node.text}"
          when Model::Assignment then "#{node.name} = #{node.expression}"
          when Model::Attribute then serialize_attribute(node)
          when Model::DocumentAttribute
            node.value ? ":#{node.key}: #{node.value}" : ":#{node.key}:"
          when Model::MetadataBlock
            # `meta { … }` is the document-level block; a namespaced one is
            # spelled `<namespace>.meta { … }`.
            serialize_brace_block(node, [node.namespace, 'meta'].compact.join('.'))
          when Model::ModuleConfig then serialize_brace_block(node, node.module_name)
          when Model::MethodCall then serialize_method_call(node)
          else
            # Inline nodes share this entry point; serialize_inline raises
            # for anything genuinely unknown.
            serialize_inline(node)
          end

        attach_header(node, body)
      end

      def serialize_interpretive(node)
        case node
        when Model::ModeDirective then "mode: #{node.mode}"
        when Model::ModuleDeclaration then serialize_module_declaration(node)
        when Model::RuleDeclaration then serialize_rule(node)
        when Model::AssertStatement then "assert #{expression_source(node)}\n"
        end
      end

      def attach_header(node, body)
        out = +''
        Array(node.anchors).each { |anchor| out << "[[#{anchor}]]\n" }
        declaration_line(node).each { |line| out << "[#{line}]\n" }
        Array(node.block_attributes).each { |text| out << "[#{text}]\n" }
        out << ".#{node.title}\n" if node.title && !node.is_a?(Model::Section)
        out << body
        out
      end

      # The declaration list of a node rebuilt from CoreModel, which has
      # the declarations as data and no verbatim block attribute line. A
      # parsed node keeps its line in `block_attributes`, so the
      # declarations are not written twice.
      def declaration_line(node)
        return [] unless node.attribute_exist?(:declarations)

        declarations = Array(node.declarations)
        return [] if declarations.empty?
        return [] if Array(node.block_attributes).any? { |text| DeclarationList.declaration?(text) }

        [DeclarationList.render(declarations)]
      end

      def serialize_section(section)
        out = +''
        # Level 0 is the document title, spelled the AsciiDoc way; a section
        # carries as many tildes as its level.
        out << (section.level.to_i.zero? ? '=' : '~' * section.level.to_i)
        out << " #{section.title}" if section.title && !section.title.to_s.empty?
        out << "\n"
        Array(section.attributes).each { |attribute| out << serialize_attribute(attribute) }
        out << "\n" unless Array(section.attributes).empty?
        out << serialize_children(section.blocks)
        out
      end

      def serialize_attribute(attribute)
        value = attribute.value
        if value.nil? || value.to_s.empty?
          "#{attribute.key}:\n"
        else
          "#{attribute.key}: #{value}\n"
        end
      end

      def serialize_children(blocks)
        bodies = Array(blocks).map { |child| serialize_node(child).chomp }.reject(&:empty?)
        bodies.empty? ? '' : "#{bodies.join("\n\n")}\n"
      end

      def serialize_paragraph(paragraph)
        "#{serialize_inlines(paragraph.inlines)}\n"
      end

      def serialize_inlines(nodes)
        Array(nodes).map { |node| serialize_inline(node) }.join
      end

      def serialize_inline(node)
        case node
        when Model::Text then node.text.to_s
        when Model::Interpolation then "{ #{node.path} }"
        when Model::Insertion then "<#{node.target}>"
        when Model::CrossReference
          node.style == 'angle' ? "<#{node.target}>" : "<<#{node.target}>>"
        when Model::Stem then "#{node.stem_type}:[#{node.content}]"
        when Model::Footnote
          node.note_id ? "footnote:#{node.note_id}[#{node.content}]" : "footnote:[#{node.content}]"
        when Model::FootnoteReference
          node.content ? "footnoteref:[#{node.target},#{node.content}]" : "footnoteref:[#{node.target}]"
        when Model::RoleSpan then "[#{node.role}]##{node.text}#"
        when Model::Entity then "&#{node.name};"
        when Model::Escape then "\\#{node.text}"
        when Model::Bold then wrap(node, '*')
        when Model::Italic then wrap(node, '_')
        when Model::Monospace then wrap(node, '`')
        when Model::Superscript then wrap(node, '^')
        when Model::Subscript then wrap(node, '~')
        when Model::Link then node.target.to_s
        else
          raise ArgumentError, "Unknown Selagraph inline: #{node.class}"
        end
      end

      def wrap(node, marker)
        "#{marker}#{serialize_inlines(node.children)}#{marker}"
      end

      def serialize_term(term)
        out = +''
        out << "[[#{term.anchor}]]\n" if term.anchor && !Array(term.anchors).include?(term.anchor)
        out << "~~~ #{term.text}\n"
        TermFields.of(term).each do |name, value|
          out << (value.nil? || value.to_s.empty? ? "#{name}:\n" : "#{name}: #{value}\n")
        end
        out << "\n" << serialize_children(term.body) if Array(term.body).any?
        out
      end

      def serialize_review(review)
        out = +'review('
        out << Array(review.arguments).map { |argument| serialize_argument(argument) }.join(', ')
        out << ") {\n"
        out << Array(review.body).map { |node| serialize_node(node) }.join("\n")
        out << "\n}\n"
      end

      def serialize_argument(argument)
        return argument.value.to_s unless argument.name

        if Array(argument.body).any?
          "#{argument.name} {\n#{serialize_children(argument.body)}}\n  }"
        else
          "#{argument.name}: #{argument.value}"
        end
      end

      def serialize_admonition(admonition)
        "#{admonition.admonition_type.upcase}: #{admonition.text}\n"
      end

      def serialize_table(table)
        out = +"|===\n"
        Array(table.rows).each do |row|
          out << Array(row.cells).map { |cell| serialize_table_cell(cell) }.join(' ')
          out << "\n"
        end
        out << "|===\n"
      end

      # Every PSV cell begins with its own `|`; a span/alignment specifier
      # sits immediately before that `|` (`4+^| text`), so the two are one
      # unit. A cell body may span lines at a `+` hard break, and the
      # model's text carries that spelling, so it is written as one.
      def serialize_table_cell(cell)
        "#{cell.format}| #{cell.text}"
      end

      def serialize_list(list)
        marker = list.ordered ? '.' : '*'
        Array(list.items).map { |item| "#{marker} #{serialize_inlines(item.inlines)}\n" }.join
      end

      def serialize_bibliography(bibliography)
        Array(bibliography.entries).map do |entry|
          id = [entry.anchor_name, entry.document_id].compact.join(',')
          "* [[[#{id}]]], #{entry.ref_text}\n"
        end.join
      end

      def serialize_definition(definition)
        "#{definition.term}:: #{definition.definition}\n"
      end

      # A delimited block is written with its fence on both sides, whether
      # its body is line-verbatim (`----`, `====`) or markup (`~~~~`). A
      # typed block's field lines come first, at the head of the body,
      # exactly as they were authored.
      def serialize_delimited(block)
        out = "#{block.delimiter}\n"
        fields = Array(block.fields)
        fields.each { |field| out << serialize_field(field) }
        content = Array(block.blocks).any? || !block.text.to_s.empty?
        out << "\n" if fields.any? && content
        if Array(block.blocks).any?
          out << serialize_children(block.blocks)
        elsif block.text.to_s.empty?
          # An empty verbatim block keeps the blank line the corpus writes
          # between its fences; a block whose body is only field lines does
          # not add one.
          out << "\n" unless fields.any?
        else
          out << "#{block.text}\n"
        end
        out << "#{block.delimiter}\n"
        out
      end

      def serialize_field(field)
        value = field.value
        if value.nil? || value.to_s.empty?
          "#{field.name}:\n"
        else
          "#{field.name}: #{value}\n"
        end
      end

      def serialize_brace_block(block, name)
        out = "#{name} {\n"
        out << serialize_entries(block.entries, 2)
        out << "}\n"
      end

      def serialize_entries(entries, indent)
        Array(entries).map do |entry|
          pad = ' ' * indent
          if Array(entry.entries).any?
            "#{pad}#{entry.key} {\n#{serialize_entries(entry.entries, indent + 2)}#{pad}}\n"
          elsif entry.value.nil? || entry.value.to_s.empty?
            "#{pad}#{entry.key}:\n"
          else
            "#{pad}#{entry.key}: #{entry.value}\n"
          end
        end.join
      end

      def serialize_method_call(call)
        out = "#{call.path}("
        out << Array(call.arguments).map { |argument| serialize_argument(argument) }.join(', ')
        out << (call.close || ')')
        if Array(call.body).any?
          out << " {\n" << Array(call.body).map { |node| serialize_node(node) }.join("\n") << "\n}\n"
        else
          out << "\n"
        end
        out
      end

      # ---- interpretive layer ----

      def serialize_module_declaration(node)
        out = "module #{node.name} {\n"
        Array(node.types).each { |type| out << "  #{serialize_type_declaration(type)}\n" }
        Array(node.metas).each { |meta| out << "  #{serialize_meta_declaration(meta)}\n" }
        Array(node.functions).each { |function| out << "  #{serialize_function_declaration(function)}\n" }
        out << "}\n"
      end

      def serialize_type_declaration(node)
        properties = type_properties(node)
        out = "type #{node.name}"
        out << " extends #{node.extends}" if node.extends
        out << (properties.empty? ? ' {}' : " { #{properties.join(', ')} }")
        out
      end

      def type_properties(node)
        properties = []
        properties << "requires: #{Array(node.requires).join(', ')}" if Array(node.requires).any?
        properties << "allows: [#{Array(node.allows).join(', ')}]" if Array(node.allows).any?
        properties << "title: #{node.title_mode}" if node.title_mode
        properties
      end

      def serialize_meta_declaration(node)
        fields = Array(node.fields).map { |field| "#{field.name}: #{field.type}" }
        return "meta #{node.name} {}" if fields.empty?

        "meta #{node.name} { #{fields.join(', ')} }"
      end

      def serialize_function_declaration(node)
        params = Array(node.params).map { |param| "#{param.name}: #{param.type}" }
        "fn #{node.name}(#{params.join(', ')}) -> #{node.result}"
      end

      def serialize_rule(node)
        lines = Array(node.expressions).map { |expression| Expression::Display.render(expression) }
        lines = Array(node.source.to_s.split("\n")) if lines.empty?
        out = "rule #{node.name}#{node.depth ? " depth: #{node.depth}" : ''} {\n"
        lines.each { |line| out << "  #{line}\n" }
        out << "}\n"
      end

      def expression_source(node)
        return Expression::Display.render(node.expression) if node.expression

        node.source.to_s
      end
    end
  end
end
