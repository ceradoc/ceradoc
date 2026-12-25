# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Expression
      # Evaluates an expression AST against a {Context} and a {Vocabulary},
      # producing a {Value}.
      #
      # A path step that resolves to nothing yields {Value.empty} rather
      # than raising — the caller (the document evaluator) decides whether
      # an empty result becomes a diagnostic. Only outright errors — an
      # unknown function, an unknown type — record a diagnostic here.
      class Evaluator
        # Document-level queries: names that answer over the document's own
        # model wherever they are asked. On a node they answer over that
        # node's descendants.
        DOCUMENT_QUERIES = {
          'sections' => Model::Section,
          'paragraphs' => Model::Paragraph,
          'tables' => Model::Table,
          'lists' => Model::List,
          'terms' => Model::Term,
          'annotations' => Model::ReviewAnnotation,
          'rules' => Model::RuleDeclaration,
          'asserts' => Model::AssertStatement
        }.freeze

        def initialize(vocabulary:, diagnostics: [])
          @vocabulary = vocabulary
          @diagnostics = diagnostics
        end

        def evaluate(node, context)
          return Value.empty if node.nil?

          case node
          when Model::LiteralExpression then evaluate_literal(node)
          when Model::PathExpression then evaluate_path(node, context)
          when Model::BinaryExpression then evaluate_binary(node, context)
          when Model::UnaryExpression then evaluate_unary(node, context)
          when Model::CallExpression then evaluate_call(node, context)
          when Model::ForExpression then evaluate_for(node, context)
          when Model::ListExpression then evaluate_list(node, context)
          else
            raise ArgumentError, "Unknown expression node: #{node.class}"
          end
        end

        private

        # ---- literals ----

        def evaluate_literal(node)
          case node.literal_type.to_s
          when 'string' then Value.scalar(node.value.to_s)
          when 'integer' then Value.scalar(node.value.to_i)
          when 'boolean' then Value.scalar(node.value == 'true')
          when 'nil' then Value.scalar(nil)
          else Value.scalar(node.value)
          end
        end

        # ---- paths ----

        def evaluate_path(node, context)
          steps = Array(node.steps)
          return Value.empty if steps.empty?

          first = steps.first
          value = root_value(first.name, context)
          value = apply_predicates(value, Array(first.predicates), context)
          steps.drop(1).each { |step| value = apply_step(value, step, context) }
          value
        end

        # A bare name resolves lexically: the bindings of the context
        # stack first, then a property of `this`, then a query over the
        # document. Nothing outside the stack is ever consulted.
        def root_value(name, context)
          case name
          when 'this' then lift(context.this)
          when 'parent' then lift(context.parent)
          when 'root', 'doc' then lift(context.doc)
          when 'types' then Value.namespace(:types)
          when 'modules' then Value.namespace(:modules)
          else
            bound = context.lookup(name)
            return bound unless bound.nil?

            property = node_attribute(context.this, name, context)
            return property unless property.nil?

            query(context.doc, name)
          end
        end

        def lift(node)
          node.nil? ? Value.empty : Value.node(node)
        end

        # A named property of a model node: a declared attribute, or one of
        # the two introspection properties `type` and `path`. Returns nil
        # when the node has no such property.
        def node_attribute(node, name, context)
          return nil unless node.is_a?(Model::Base)

          case name
          when 'type' then Value.scalar(node_type(node))
          when 'path' then lift_path(path_of(node, context))
          when 'id' then lift_identifier(node)
          else
            return nil unless node.class.attributes.key?(name.to_sym)

            Value.lift(node.public_send(name))
          end
        end

        def lift_path(path)
          path.nil? ? Value.empty : Value.scalar(path)
        end

        # A node's identifier: its `id` attribute, or the anchor a heading
        # or block header gave it.
        def lift_identifier(node)
          identifier = node.id || Array(node.anchors).first
          identifier.nil? ? Value.empty : Value.scalar(identifier)
        end

        # The semantic type of a node: a section's declared `type:`, or the
        # model kind of an untyped node.
        def node_type(node)
          if node.is_a?(Model::Section)
            node.semantic_type || 'section'
          else
            node.model_type.to_s.downcase
          end
        end

        # A stable structural address for a node (`doc.blocks[1].blocks[0]`).
        def path_of(node, context)
          document = context.doc
          return nil unless document.is_a?(Model::Document)

          Tree.path_of(document, node)
        end

        # A typed query over a node's descendants: `sections` on the
        # document is every section, on a section it is that section's own
        # subsections.
        def query(node, name)
          klass = DOCUMENT_QUERIES[name]
          return Value.empty if klass.nil?

          nodes = Tree.collect(node, klass)
          nodes.shift if nodes.first.equal?(node)
          Value.list(nodes.map { |found| Value.node(found) })
        end

        # ---- steps and predicates ----

        def apply_step(value, step, context)
          value = step_value(value, step.name, context)
          apply_predicates(value, Array(step.predicates), context)
        end

        def step_value(value, name, context)
          case value.kind
          when :empty then Value.empty
          when :list then map_list(value, name, context)
          when :node then step_node(value.data, name, context)
          when :types then step_types(name)
          when :modules then step_modules(name)
          else Value.empty
          end
        end

        def map_list(value, name, context)
          items = value.data.flat_map do |item|
            step_value(item, name, context).to_list
          end
          Value.list(items)
        end

        def step_node(node, name, context)
          property = node_attribute(node, name, context)
          return property unless property.nil?

          query(node, name)
        end

        def step_types(name)
          case name
          when 'available', 'names'
            Value.list(@vocabulary.type_names.map { |type_name| Value.scalar(type_name) })
          else Value.empty
          end
        end

        def step_modules(name)
          return Value.empty unless %w[loaded names].include?(name)

          Value.list(@vocabulary.module_names.map { |module_name| Value.scalar(module_name) })
        end

        def apply_predicates(value, predicates, context)
          return value if predicates.empty?
          return Value.empty if value.empty?

          kept = value.to_list.select { |item| predicates_match?(item, predicates, context) }
          Value.list(kept)
        end

        def predicates_match?(item, predicates, context)
          item_context = context_for_item(context, item)
          predicates.all? { |predicate| evaluate(predicate, item_context).truthy? }
        end

        def context_for_item(context, item)
          item.node? ? context.push(item.data) : context
        end

        # ---- operators ----

        def evaluate_binary(node, context)
          case node.operator
          when 'and' then evaluate_and(node, context)
          when 'or' then evaluate_or(node, context)
          else compare(node.operator, evaluate(node.left, context), evaluate(node.right, context))
          end
        end

        def evaluate_and(node, context)
          left = evaluate(node.left, context)
          return Value.scalar(false) unless left.truthy?

          Value.scalar(evaluate(node.right, context).truthy?)
        end

        def evaluate_or(node, context)
          left = evaluate(node.left, context)
          return Value.scalar(true) if left.truthy?

          Value.scalar(evaluate(node.right, context).truthy?)
        end

        def compare(operator, left, right)
          case operator
          when '==' then Value.scalar(left == right)
          when '!=' then Value.scalar(left != right)
          when '~='
            return Value.empty if left.empty? || right.empty?

            Value.scalar(glob_match?(text_of(left), text_of(right)))
          when '>', '<', '>=', '<='
            return Value.empty if left.empty? || right.empty?

            ordered(operator, left, right)
          else Value.empty
          end
        end

        def ordered(operator, left, right)
          left_value = comparable(left)
          right_value = comparable(right)
          result =
            case operator
            when '>' then left_value > right_value
            when '<' then left_value < right_value
            when '>=' then left_value >= right_value
            when '<=' then left_value <= right_value
            end
          Value.scalar(result)
        rescue ArgumentError
          Value.scalar(false)
        end

        def comparable(value)
          value.scalar? ? value.data : value.to_s
        end

        def text_of(value)
          value.scalar? ? value.data.to_s : value.to_s
        end

        def glob_match?(value, pattern)
          Regexp.new("\\A#{glob_source(pattern.to_s)}\\z").match?(value.to_s)
        end

        def glob_source(pattern)
          pattern.each_char.map do |character|
            case character
            when '*' then '.*'
            when '?' then '.'
            else Regexp.escape(character)
            end
          end.join
        end

        def evaluate_unary(node, context)
          case node.operator
          when 'not' then Value.scalar(!evaluate(node.operand, context).truthy?)
          else Value.empty
          end
        end

        # ---- calls ----

        def evaluate_call(node, context)
          name = node.name.to_s
          arguments = Array(node.arguments).map { |argument| evaluate(argument, context) }
          case name
          when 'count' then builtin_count(arguments)
          when 'entry' then builtin_entry(arguments)
          when 'section' then builtin_section(arguments)
          when 'join' then builtin_join(arguments)
          when 'text' then builtin_text(arguments)
          when 'model.describe' then builtin_describe(arguments)
          else unknown_function(name)
          end
        end

        def unknown_function(name)
          @diagnostics << Diagnostic.new(code: :unknown_function,
                                         message: "unknown function: #{name}", path: name)
          Value.empty
        end

        def builtin_count(arguments)
          value = arguments.first || Value.empty
          count = case value.kind
                  when :list then value.data.size
                  when :empty then 0
                  else 1
                  end
          Value.scalar(count)
        end

        def builtin_entry(arguments)
          title = text_argument(arguments, 0)
          identifier = text_argument(arguments, 1)
          anchors = identifier ? [identifier] : []
          Value.node(Model::Paragraph.new(lines: [title.to_s],
                                          inlines: inline_nodes(title.to_s),
                                          anchors: anchors))
        end

        def builtin_section(arguments)
          title = text_argument(arguments, 0)
          type = text_argument(arguments, 1)
          attributes = type ? [Model::Attribute.new(key: 'type', value: type)] : []
          Value.node(Model::Section.new(level: 2, title: title,
                                        title_inlines: inline_nodes(title.to_s),
                                        attributes: attributes, blocks: []))
        end

        def builtin_join(arguments)
          separator = text_argument(arguments, 1).to_s
          items = (arguments.first || Value.empty).to_list.map(&:to_s)
          Value.scalar(items.join(separator))
        end

        def builtin_text(arguments)
          Value.scalar(text_argument(arguments, 0).to_s)
        end

        def builtin_describe(arguments)
          name = text_argument(arguments, 0)
          if name.nil? || name.empty?
            @diagnostics << Diagnostic.new(code: :unknown_type,
                                           message: 'model.describe requires a type name')
            return Value.empty
          end
          description = @vocabulary.describe(name)
          if description.nil?
            @diagnostics << Diagnostic.new(code: :unknown_type,
                                           message: "unknown type: #{name}", path: name)
            return Value.empty
          end
          Value.scalar(description)
        end

        def text_argument(arguments, index)
          value = arguments[index]
          return nil if value.nil? || value.empty?

          value.to_s
        end

        def inline_nodes(text)
          Ceradoc::Selagraph::Parser.new.parse_inlines(text)
        end

        # ---- lists ----

        def evaluate_list(node, context)
          Value.list(Array(node.items).map { |item| evaluate(item, context) })
        end

        # ---- comprehensions ----

        def evaluate_for(node, context)
          source = evaluate(node.source, context)
          results = []
          source.to_list.each do |item|
            item_context = context_for_item(context, item).bind(node.variable, item)
            next if node.where && !evaluate(node.where, item_context).truthy?

            Array(node.body).each do |expression|
              results.concat(evaluate(expression, item_context).to_list)
            end
          end
          Value.list(results)
        end
      end
    end
  end
end
