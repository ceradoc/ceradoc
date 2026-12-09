# frozen_string_literal: true

module Ceradoc
  module AsciiDoc
    module Model
      autoload :Resolvable, "#{__dir__}/resolvable"

      # Embed directive element (metanorma flavor, #397): a whole
      # document adopted at the directive position — the
      # document-grain sibling of Include. Round-trips verbatim.
      #
      # @example
      #   embed = Ceradoc::AsciiDoc::Model::Embed.new
      #   embed.path = "part1.adoc"
      #   embed.to_adoc # => "embed::part1.adoc[]\n"
      class Embed < Base
        include Resolvable

        attribute :path, :string
        attribute :attributes, Ceradoc::AsciiDoc::Model::AttributeList, default: lambda {
          Ceradoc::AsciiDoc::Model::AttributeList.new
        }
        attribute :line_break, :string, default: -> { "\n" }

        def reference_path
          path
        end

        def reference_type
          :embed
        end

        def reference_options
          {}
        end
      end
    end
  end
end
