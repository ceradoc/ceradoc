# frozen_string_literal: true

module Ceradoc
  module Selagraph
    # Evaluates an interpretive Selagraph document.
    #
    # Evaluation is a pure function of (document, modules, options): the
    # input model is never mutated, the result is a new document plus the
    # diagnostics raised on the way and the outcome of every `assert`.
    # Nothing is read from the clock, the filesystem or a random source, so
    # the same input always yields the same result and can be evaluated in
    # any Ractor.
    #
    # Pipeline:
    #   1. the vocabulary is built from the document's `module` blocks (and
    #      any modules passed in), and `use` imports are checked against it;
    #   2. `rule` blocks are evaluated, each rule's product spliced into the
    #      document after the rule, until a fixpoint, the rule's own `depth:`
    #      bound or the evaluation's `max_depth` option;
    #   3. `{ … }` expressions are evaluated against the context stack;
    #   4. sections typed with a declared type are checked against its
    #      slots (the module is the schema);
    #   5. `assert` statements are evaluated and reported.
    #
    # A `markup` document is returned untouched: nothing evaluates.
    class Evaluator
      # The bound on rule derivation: a rule whose product keeps producing
      # new matches stops after this many passes and the bound is reported
      # as a diagnostic. A rule's own `depth:` slot may state a tighter bound.
      DEFAULT_MAX_DEPTH = 8

      # Nodes that are program rather than content when a section is checked
      # against its declared type.
      PROGRAM_NODES = [Model::Attribute, Model::RuleDeclaration, Model::AssertStatement,
                       Model::ModuleDeclaration, Model::ModuleImport, Model::Anchor,
                       Model::DocumentAttribute, Model::Preamble, Model::ModeDirective].freeze

      # The slot name of each content node class, as a type's `allows:` list
      # spells it.
      CONTENT_KINDS = {
        Model::Section => 'section', Model::Paragraph => 'paragraph', Model::List => 'list',
        Model::Table => 'table', Model::Image => 'image', Model::Term => 'term',
        Model::Definition => 'definition', Model::Admonition => 'admonition',
        Model::DelimitedBlock => 'block', Model::Bibliography => 'bibliography',
        Model::ReviewAnnotation => 'annotation'
      }.freeze

      # Node classes that occupy a frame of the context stack when the
      # evaluator walks into them: document → module → section → block →
      # annotation.
      FRAME_CLASSES = [Model::Section, Model::Paragraph, Model::Table, Model::List,
                       Model::Term, Model::Admonition, Model::Definition,
                       Model::DelimitedBlock, Model::Bibliography, Model::Image,
                       Model::ReviewAnnotation, Model::ModuleDeclaration,
                       Model::RuleDeclaration, Model::AssertStatement].freeze

      # What one rule derived in the pass just run: the blocks of its
      # product, their source signatures (what `changed?` compares), and how
      # many times the rule has been derived — the state a rule's `depth:`
      # bound is decided against.
      RuleState = Struct.new(:product, :signatures, :passes, keyword_init: true)

      class << self
        def evaluate(document, modules: [], options: {})
          new(document, modules: modules, options: options).evaluate
        end
      end

      def initialize(document, modules: [], options: {})
        @document = document
        @extra_modules = Array(modules)
        @options = options || {}
      end

      def evaluate
        return EvaluationResult.new(mode: @document.mode, document: @document) unless
          @document.interpretive?

        diagnostics = []
        vocabulary = build_vocabulary(diagnostics)
        expressions = Expression::Evaluator.new(vocabulary: vocabulary, diagnostics: diagnostics)
        document = derive(@document, expressions, diagnostics)
        document = interpolate(document, expressions, diagnostics)
        validate_types(document, vocabulary, diagnostics)
        assertions = evaluate_assertions(document, expressions, diagnostics)
        EvaluationResult.new(mode: @document.mode, document: document,
                             diagnostics: diagnostics.uniq, assertions: assertions,
                             vocabulary: vocabulary)
      end

      private

      # ---- vocabulary ----

      def build_vocabulary(diagnostics)
        declarations = Tree.collect(@document, Model::ModuleDeclaration)
        declarations.concat(extra_module_declarations)
        vocabulary = Vocabulary.build(declarations)
        check_imports(vocabulary, diagnostics)
        vocabulary
      end

      def extra_module_declarations
        @extra_modules.flat_map do |item|
          case item
          when Model::ModuleDeclaration then [item]
          when Model::Document then Tree.collect(item, Model::ModuleDeclaration)
          when String then Tree.collect(Ceradoc::Selagraph.parse(item), Model::ModuleDeclaration)
          else
            raise ArgumentError, "Cannot read a Selagraph module from #{item.class}"
          end
        end
      end

      # A declared type is a schema: a section typed with a declared type is
      # checked against the title it requires and the content it allows. The
      # check runs on the derived document, so content a rule derived is
      # held to the same schema as authored content.
      def validate_types(document, vocabulary, diagnostics)
        Tree.collect(document, Model::Section).each do |section|
          type = vocabulary.type(section.semantic_type.to_s)
          next if type.nil?

          check_title(section, type, diagnostics)
          check_requires(section, type, diagnostics)
          check_allows(section, type, vocabulary, diagnostics)
        end
      end

      # A title is required when the type says `title: required` or lists
      # `title` under `requires:`; `title: none` forbids one.
      def check_title(section, type, diagnostics)
        title = section.title.to_s.strip
        title = section.declared_title.to_s.strip if title.empty?
        required = type.title_mode == 'required' || Array(type.requires).include?('title')
        if required && title.empty?
          diagnostics << Diagnostic.new(code: :schema_violation,
                                        message: "#{type.qualified_name} requires a title")
        elsif type.title_mode == 'none' && !title.empty?
          diagnostics << Diagnostic.new(code: :schema_violation,
                                        message: "#{type.qualified_name} allows no title")
        end
      end

      def check_requires(section, type, diagnostics)
        Array(type.requires).each do |slot|
          next if slot == 'title'
          next if content_kinds(section).include?(slot)

          diagnostics << Diagnostic.new(code: :schema_violation,
                                        message: "#{type.qualified_name} requires #{slot}")
        end
      end

      def check_allows(section, type, vocabulary, diagnostics)
        slots = type.allowed_slots(vocabulary)
        return if slots.empty?

        content_kinds(section).each do |kind|
          next if slots.include?(kind)

          diagnostics << Diagnostic.new(code: :schema_violation,
                                        message: "#{type.qualified_name} does not allow #{kind}")
        end
      end

      # The content kinds of a section's direct children, in order. Attribute
      # lines and interpretive declarations are program, not content.
      def content_kinds(section)
        Array(section.blocks).reject { |block| PROGRAM_NODES.any? { |klass| block.is_a?(klass) } }
                             .map { |block| content_kind(block) }
      end

      def content_kind(node)
        CONTENT_KINDS.each { |klass, kind| return kind if node.is_a?(klass) }

        node.model_type.to_s.downcase
      end

      # `use iso-standard` imports a declared module; importing one the
      # vocabulary does not declare is reported.
      def check_imports(vocabulary, diagnostics)
        Tree.collect(@document, Model::ModuleImport).each do |import|
          next if vocabulary.module?(import.name)

          diagnostics << Diagnostic.new(code: :unknown_module,
                                        message: "unknown module: #{import.name}",
                                        path: import.name)
        end
      end

      # ---- rules ----

      def derive(document, expressions, diagnostics)
        max_depth = bound
        working = document
        states = {}.compare_by_identity
        depth = 0
        loop do
          next_states = {}.compare_by_identity
          working = rebuild_rules(working, Context.for_document(working), states,
                                  next_states, expressions, diagnostics)
          break unless derived?(next_states) && changed?(states, next_states)

          states = next_states
          depth += 1
          next unless depth >= max_depth

          diagnostics << Diagnostic.new(
            code: :rule_depth_exceeded,
            message: "rule recursion depth bound (#{max_depth}) exceeded"
          )
          break
        end
        working
      end

      # True when any rule derived a different product than in the previous
      # pass. The state tables are identity-keyed on the rule node.
      def changed?(previous, current)
        return true unless previous.size == current.size

        current.any? do |rule, state|
          earlier = previous[rule]
          earlier.nil? || earlier.signatures != state.signatures
        end
      end

      # True when this pass derived any block at all: a pass that derived
      # nothing cannot change what the next pass would match.
      def derived?(states)
        states.values.any? { |state| state.signatures.any? }
      end

      def bound
        Integer(@options[:max_depth] || @options['max_depth'] || DEFAULT_MAX_DEPTH)
      end

      # One derivation pass: rebuild the document, replacing every rule by
      # the rule followed by its product. The previous product (skipped by
      # its recorded length) is dropped.
      def rebuild_rules(document, context, previous, next_states, expressions, diagnostics)
        blocks = rebuild_rules_blocks(Array(document.blocks), context, previous,
                                      next_states, expressions, diagnostics)
        Model::Document.new(shebang: document.shebang, blocks: blocks)
      end

      def rebuild_rules_blocks(blocks, context, previous, next_states, expressions, diagnostics)
        out = []
        nodes = Array(blocks)
        index = 0
        while index < nodes.length
          node = nodes[index]
          if node.is_a?(Model::RuleDeclaration)
            index += derive_rule(node, nodes, index, context, out, previous, next_states,
                                 expressions, diagnostics)
          else
            out.concat(rebuild_rules_node(node, context, previous, next_states,
                                          expressions, diagnostics))
            index += 1
          end
        end
        out
      end

      # Emits the rule followed by its product. A rule that states `depth: n`
      # is derived at most n times: past that the product of the last
      # derivation within the bound stands. The rule's previous product —
      # recorded by an earlier pass of this evaluation, or left in the
      # document by an earlier evaluation — is not emitted again, so
      # evaluating a derived document is idempotent.
      def derive_rule(rule, nodes, index, context, out, previous, next_states, expressions,
                      diagnostics)
        state = previous[rule]
        product = rule_product(rule, context.push(rule), expressions, diagnostics)
        signatures = product.map { |block| signature(block) }
        passes = (state ? state.passes : 0) + 1
        if over_bound?(rule, passes)
          report_rule_bound(rule, Array(state&.signatures), signatures, diagnostics)
          product = state ? state.product : []
          signatures = state ? state.signatures : []
          passes = state ? state.passes : 0
        end
        next_states[rule] = RuleState.new(product: product, signatures: signatures, passes: passes)
        out << rule
        out.concat(product)
        skipped = [Array(state&.product).length, matching_after(nodes, index + 1, signatures)].max
        skipped + 1
      end

      # Whether this pass would derive the rule more times than its own
      # `depth:` slot allows. A rule that states no bound is bounded only by
      # the evaluation's `max_depth` option.
      def over_bound?(rule, passes)
        return false if rule.depth.nil?

        passes > rule.depth
      end

      # The bound is reported when it stopped something: a rule that would
      # have derived the same product again is at a fixpoint, not over its
      # bound.
      def report_rule_bound(rule, previous_signatures, signatures, diagnostics)
        return if previous_signatures == signatures

        diagnostics << Diagnostic.new(
          code: :rule_depth_exceeded,
          message: "rule #{rule.name} recursion depth bound (#{rule.depth}) exceeded"
        )
      end

      # How many of the blocks that follow a rule are that rule's own
      # product, compared by source spelling.
      def matching_after(nodes, start, signatures)
        count = 0
        signatures.each_with_index do |text, offset|
          candidate = nodes[start + offset]
          break unless candidate && signature(candidate) == text

          count += 1
        end
        count
      end

      def signature(block)
        Serializer.new.serialize(block)
      end

      def rebuild_rules_node(node, context, previous, next_states, expressions, diagnostics)
        case node
        when Model::Section
          [rebuild(node, blocks: rebuild_rules_blocks(Array(node.blocks), context.push(node),
                                                      previous, next_states,
                                                      expressions, diagnostics))]
        when Model::ReviewAnnotation
          [rebuild(node, body: rebuild_rules_blocks(Array(node.body), context.push(node),
                                                    previous, next_states,
                                                    expressions, diagnostics))]
        when Model::DelimitedBlock
          return [node] if Array(node.blocks).empty?

          [rebuild(node, blocks: rebuild_rules_blocks(Array(node.blocks), context.push(node),
                                                      previous, next_states,
                                                      expressions, diagnostics))]
        else
          [node]
        end
      end

      # The blocks a rule derives: each expression's value turned into
      # blocks — a node is itself, a list flattens, a scalar becomes a
      # paragraph.
      def rule_product(rule, context, expressions, diagnostics)
        if Array(rule.expressions).empty? && !rule.source.to_s.strip.empty?
          diagnostics << Diagnostic.new(code: :expression_error,
                                        message: "cannot parse rule #{rule.name}: #{rule.source}",
                                        path: rule.name)
          return []
        end

        Array(rule.expressions).flat_map do |expression|
          blocks_from_value(expressions.evaluate(expression, context))
        end
      end

      def blocks_from_value(value)
        case value.kind
        when :node then [value.data]
        when :list then value.data.flat_map { |item| blocks_from_value(item) }
        when :scalar then [paragraph(value.data.to_s)]
        else []
        end
      end

      def paragraph(text)
        Model::Paragraph.new(lines: [text], inlines: inline_nodes(text))
      end

      # ---- interpolation ----

      def interpolate(document, expressions, diagnostics)
        blocks = Array(document.blocks).map do |block|
          transform_node(block, Context.for_document(document).push(block), expressions, diagnostics)
        end
        Model::Document.new(shebang: document.shebang, blocks: blocks)
      end

      def transform_node(node, context, expressions, diagnostics)
        return node unless node.is_a?(Model::Base)
        return evaluate_interpolation(node, context, expressions, diagnostics) if node.is_a?(Model::Interpolation)

        attributes = {}
        changes = {}
        node.class.attributes.each_key do |name|
          next if name == :model_type

          value = node.public_send(name)
          new_value = transform_value(value, context, expressions, diagnostics)
          changes[name] = new_value unless new_value.equal?(value)
          attributes[name] = new_value
        end
        return node if changes.empty?

        refresh_derived_text(node, attributes, changes)
        node.class.new(**attributes)
      end

      def transform_value(value, context, expressions, diagnostics)
        case value
        when Array
          mapped = value.map { |item| transform_value(item, context, expressions, diagnostics) }
          mapped.each_with_index.any? { |item, index| !item.equal?(value[index]) } ? mapped : value
        when Model::Base
          child_context = frame_node?(value) ? context.push(value) : context
          transform_node(value, child_context, expressions, diagnostics)
        else
          value
        end
      end

      def frame_node?(node)
        FRAME_CLASSES.any? { |klass| node.is_a?(klass) }
      end

      # Every node keeps a flat text copy beside its inline run — a
      # paragraph's `lines`, a cell's `text`, a section's `title` — so the
      # copy is refreshed when the run it was derived from was evaluated.
      # Only a run that actually changed refreshes its copy: an unchanged run
      # may carry markup the flat text keeps verbatim.
      def refresh_derived_text(node, attributes, changes)
        if changes.key?(:inlines)
          text = inline_text(attributes[:inlines])
          attributes[:lines] = text.split("\n") if node.is_a?(Model::Paragraph) ||
                                                   node.is_a?(Model::ListItem)
          attributes[:text] = text if node.is_a?(Model::TableCell) || node.is_a?(Model::Admonition)
          attributes[:definition] = text if node.is_a?(Model::Definition)
        end
        return unless node.is_a?(Model::Section) && changes.key?(:title_inlines)

        attributes[:title] = inline_text(attributes[:title_inlines])
      end

      def evaluate_interpolation(node, context, expressions, diagnostics)
        source = node.path.to_s
        expression = parse_expression(source, diagnostics)
        return node if expression.nil?

        before = diagnostics.length
        value = expressions.evaluate(expression, context)
        if value.empty?
          if diagnostics.length == before
            diagnostics << Diagnostic.new(code: :unresolved_path,
                                          message: "unresolved path: { #{source} }",
                                          path: source)
          end
          return node
        end
        Model::Text.new(text: value.to_s)
      end

      def parse_expression(source, diagnostics)
        Expression::Parser.parse(source)
      rescue Expression::ParseError => e
        diagnostics << Diagnostic.new(code: :expression_error,
                                      message: "cannot parse expression: #{source} (#{e.message})",
                                      path: source)
        nil
      end

      # ---- assertions ----

      def evaluate_assertions(document, expressions, diagnostics)
        assertions = []
        walk_blocks(Array(document.blocks), Context.for_document(document)) do |node, context|
          next unless node.is_a?(Model::AssertStatement)

          assertions << evaluate_assertion(node, context, expressions, diagnostics)
        end
        assertions
      end

      def walk_blocks(blocks, context, &block)
        Array(blocks).each do |node|
          node_context = context.push(node)
          yield node, node_context
          walk_blocks(Tree.child_blocks(node), node_context, &block)
        end
      end

      def evaluate_assertion(node, context, expressions, diagnostics)
        source = assert_source(node)
        if node.expression.nil?
          diagnostics << Diagnostic.new(code: :expression_error,
                                        message: "cannot parse assertion: #{source}",
                                        path: source)
          return Assertion.new(source: source, passed: false)
        end

        value = expressions.evaluate(node.expression, context)
        Assertion.new(source: source, passed: value.truthy?, value: value)
      end

      def assert_source(node)
        node.expression ? Expression::Display.render(node.expression) : node.source.to_s
      end

      # ---- helpers ----

      def rebuild(node, changes)
        attributes = {}
        node.class.attributes.each_key do |name|
          next if name == :model_type

          attributes[name] = node.public_send(name)
        end
        node.class.new(**attributes, **changes)
      end

      def inline_nodes(text)
        Ceradoc::Selagraph::Parser.new.parse_inlines(text)
      end

      # The flat text of an inline run (used to refresh `lines`).
      def inline_text(nodes)
        Array(nodes).map do |node|
          case node
          when Model::Text then node.text.to_s
          when Model::Entity then "&#{node.name};"
          when Model::Escape then node.text.to_s
          when Model::Interpolation then "{ #{node.path} }"
          when Model::Insertion then "<#{node.target}>"
          when Model::CrossReference then "<<#{node.target}>>"
          when Model::Stem then "stem:[#{node.content}]"
          when Model::Footnote then "footnote:[#{node.content}]"
          when Model::FootnoteReference then "footnoteref:[#{node.target}]"
          when Model::RoleSpan then node.text.to_s
          when Model::Link then node.target.to_s
          when Model::Bold, Model::Italic, Model::Monospace, Model::Superscript, Model::Subscript
            inline_text(node.children)
          else ''
          end
        end.join
      end
    end
  end
end
