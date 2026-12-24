# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      # Declared adoc serialization for fixed-shape block elements (SSOT
      # stage 4, ceradoc#388): the model declares its line composition —
      # each line names a field, a format, how the field renders, and
      # whether a newline terminates it — and one generic strategy
      # (Serializer::Serializers::Block::Declared) renders the
      # declaration. Paragraph adds the trailing-newline spacing policy,
      # the one algorithmic residue (named `spacing: :paragraph`); the
      # per-element Header/Paragraph serializer classes retired.
      #
      #   class Header < Base
      #     include AdocBlock
      #     adoc_block lines: [
      #       { field: :id, format: '[[%s]]' },
      #       { field: :title, format: '= %s' },
      #       { field: :author, render: :adoc, newline: false },
      #       { field: :revision, render: :adoc, newline: false }
      #     ]
      #   end
      module AdocBlock
        def self.included(base)
          base.extend(ClassMethods)
        end

        module ClassMethods
          # @param lines [Array<Hash>] ordered line rules; each rule:
          #   `field` (attribute name), `format` (sprintf string, default
          #   '%s'), `render` (:string default; :child serializes the
          #   field as a child node, :adoc serializes via the registry,
          #   :anchor replicates the Anchorable anchor-line contract,
          #   :content serializes the field's collection as content),
          #   `newline` (append "\n", default true), `when` (:present —
          #   emit only when the field is present and non-empty),
          #   `unless_single_line` (skip when the model's single-line
          #   attribute is set). The last rule with `render: :content`
          #   is the block's content.
          # @param spacing [:none, :paragraph] the trailing-newline
          #   policy: :paragraph keeps the semantic/exact trailing
          #   newlines contract, suppressed in single-line mode and at
          #   the document's last element (context).
          # @param single_line [Symbol, nil] the boolean attribute that
          #   switches the model to single-line mode (table-cell
          #   paragraphs): suppresses `unless_single_line` lines and the
          #   spacing policy.
          #
          # Declaration only stores the spec: the Declared strategy
          # registers every declaring model when the serializer side
          # loads (after the model walk completes) — registering here
          # would autoload the serializer chain mid-walk, the load-order
          # defect class that #445 fixed for the ListItem reopen.
          def adoc_block(lines:, spacing: :none, single_line: nil)
            frozen_lines = lines.map do |line|
              line.transform_values do |value|
                value.is_a?(String) ? value.dup.freeze : value
              end.freeze
            end.freeze
            @adoc_block_spec = { lines: frozen_lines, spacing: spacing,
                                 single_line: single_line }.freeze
          end

          def adoc_block_spec
            @adoc_block_spec
          end
        end
      end
    end
  end
end
