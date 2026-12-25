# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Expression
      # Expression AST -> canonical source text. The rendering is stable:
      # parsing the rendered text yields the same AST, so an expression
      # survives the round trip through CoreModel as source.
      module Display
        OPERAND_PARENTHESISED = [Model::BinaryExpression, Model::UnaryExpression,
                                 Model::ForExpression].freeze

        class << self
          def render(node)
            return '' if node.nil?

            case node
            when Model::LiteralExpression then render_literal(node)
            when Model::PathExpression then render_path(node)
            when Model::BinaryExpression then render_binary(node)
            when Model::UnaryExpression then render_unary(node)
            when Model::CallExpression then render_call(node)
            when Model::ForExpression then render_for(node)
            when Model::ListExpression then render_list(node)
            else
              raise ArgumentError, "Cannot render #{node.class} as an expression"
            end
          end

          private

          def render_literal(node)
            case node.literal_type.to_s
            when 'string' then quote(node.value.to_s)
            when 'boolean' then node.value.to_s
            when 'nil' then 'nil'
            else node.value.to_s
            end
          end

          def quote(value)
            escaped = value.gsub('\\', '\\\\\\\\').gsub('"', '\\"').gsub("\n", '\\n')
            "\"#{escaped}\""
          end

          def render_path(node)
            Array(node.steps).map { |step| render_step(step) }.join('.')
          end

          def render_step(step)
            predicates = Array(step.predicates).map { |predicate| "[#{render(predicate)}]" }.join
            "#{step.name}#{predicates}"
          end

          def render_binary(node)
            "#{operand(node.left)} #{node.operator} #{operand(node.right)}"
          end

          def render_unary(node)
            "not #{operand(node.operand)}"
          end

          def render_call(node)
            arguments = Array(node.arguments).map { |argument| render(argument) }.join(', ')
            "#{node.name}(#{arguments})"
          end

          def render_list(node)
            items = Array(node.items).map { |item| render(item) }.join(', ')
            "[#{items}]"
          end

          def render_for(node)
            out = "for #{node.variable} in #{operand(node.source)}"
            out << " where #{render(node.where)}" if node.where
            out << " { #{Array(node.body).map { |expression| render(expression) }.join('; ')} }"
            out
          end

          def operand(node)
            return "(#{render(node)})" if OPERAND_PARENTHESISED.any? { |klass| node.is_a?(klass) }

            render(node)
          end
        end
      end
    end
  end
end
