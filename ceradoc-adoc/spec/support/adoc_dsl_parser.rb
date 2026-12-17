# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Parser
      DSL_DIR = File.expand_path('adoc_dsl', __dir__)

      autoload :Admonition, "#{DSL_DIR}/admonition"
      autoload :AttributeList, "#{DSL_DIR}/attribute_list"
      autoload :Bibliography, "#{DSL_DIR}/bibliography"
      autoload :Block, "#{DSL_DIR}/block"
      autoload :BlockHeader, "#{DSL_DIR}/block_header"
      autoload :Citation, "#{DSL_DIR}/citation"
      autoload :Content, "#{DSL_DIR}/content"
      autoload :DocumentAttributes, "#{DSL_DIR}/document_attributes"
      autoload :Header, "#{DSL_DIR}/header"
      autoload :Inline, "#{DSL_DIR}/inline"
      autoload :List, "#{DSL_DIR}/list"
      autoload :Paragraph, "#{DSL_DIR}/paragraph"
      autoload :RuleDispatcher, "#{DSL_DIR}/rule_dispatcher"
      autoload :Section, "#{DSL_DIR}/section"
      autoload :Stem, "#{DSL_DIR}/stem"
      autoload :Table, "#{DSL_DIR}/table"
      autoload :Term, "#{DSL_DIR}/term"
      autoload :Text, "#{DSL_DIR}/text"

      # Ruby-DSL parity reference for the PARG grammar. Test-only.
      class DslReference < Parsanol::Parser
        include Admonition
        include AttributeList
        include Bibliography
        include Block
        include BlockHeader
        include Citation
        include Content
        include DocumentAttributes
        include Header
        include Inline
        include List
        include Paragraph
        include Section
        include Table
        include Term
        include Text
        include Stem

        root :document

        rule(:document) do
          (
            header.as(:header) |
            document_attributes |
            section |
            admonition_line |
            bib_entry |
            block |
            block_image |
            comment_block |
            comment_line |
            include_directive |
            list |
            table.as(:table) |
            page_break.as(:page_break) |
            paragraph |
            tag |
            empty_line.as(:line_break) |
            any.as(:unparsed)
          ).repeat.as(:document)
        end

        def rule_dispatch(rule_name, *, **)
          RuleDispatcher.dispatch(self, rule_name, *, **)
        end

        def _rule_dispatch_cache
          @_rule_dispatch_cache ||= {}
        end
      end

      RuleDispatcher.apply(DslReference)
    end
  end
end
