# frozen_string_literal: true

module Ceradoc
  module Markdown
    # Splits Markdown source around Ceradoc include::/embed:: directives so a
    # Markdown tree can contain mixed-format links without reinterpreting the
    # target in Markdown. Parsing remains graph-first: directives become
    # CoreModel link nodes, never file I/O during parse.
    module Directives
      DIRECTIVE_PATTERN = /\A(include|embed)::([^\[\s]+)\[([^\]]*)\]\s*\z/
      FENCE_PATTERN = /\A\s{0,3}(`{3,}|~{3,})/

      class << self
        def directive_source?(text)
          return false unless text.is_a?(String)
          return false unless text.include?('include::') || text.include?('embed::')

          split(text).any? { |kind, _| kind != :markdown }
        end

        # @return [Array<Array(Symbol, Object)>] :markdown/Source or
        #   [:include/:embed, typed directive data]
        def split(text)
          segments = []
          buffer = +''
          fence = nil

          text.to_s.each_line do |line|
            if fence
              buffer << line
              fence = nil if closing_fence?(line, fence)
              next
            end

            if (match = FENCE_PATTERN.match(line))
              fence = match[1]
              buffer << line
              next
            end

            if (match = DIRECTIVE_PATTERN.match(line.chomp))
              segments << [:markdown, buffer] unless buffer.empty?
              segments << [match[1].to_sym, directive_data(match[2], match[3])]
              buffer = +''
            else
              buffer << line
            end
          end

          segments << [:markdown, buffer] unless buffer.empty?
          segments
        end

        def to_core(text)
          children = []
          first_document = nil

          split(text).each do |kind, data|
            case kind
            when :markdown
              next if data.strip.empty?

              core = Ceradoc::Native.md_to_core_model(
                Ceradoc::Native.parse_markdown_model(data)
              )
              first_document ||= core
              children.concat(Array(core.children))
            when :include
              children << Ceradoc::CoreModel::Include.new(
                target: data[:target],
                options: data[:options],
                raw_options: data[:raw_options]
              )
            when :embed
              children << Ceradoc::CoreModel::Embed.new(
                target: data[:target],
                options: data[:options],
                raw_options: data[:raw_options]
              )
            end
          end

          document = first_document ? first_document.dup : Ceradoc::CoreModel::DocumentElement.new
          document.children = children
          document
        end

        private

        def directive_data(target, raw_options)
          {
            target: target,
            raw_options: raw_options,
            options: parse_options(raw_options)
          }
        end

        def parse_options(raw)
          attrs = raw.to_s.split(',').each_with_object({}) do |entry, acc|
            key, value = entry.split('=', 2)
            next if key.nil? || key.strip.empty?

            acc[key.strip] = value ? value.strip : ''
          end
          Ceradoc::CoreModel::IncludeOptions.from_hash(attrs)
        end

        def closing_fence?(line, fence)
          marker = Regexp.escape(fence[0])
          line.match?(/\A\s{0,3}#{marker}{#{fence.length},}\s*\z/)
        end
      end
    end
  end
end
