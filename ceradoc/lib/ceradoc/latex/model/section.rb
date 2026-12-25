# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # `\chapter` / `\section` / `\subsection` / `\subsubsection` /
      # `\paragraph`. The heading text is inline content, so formatting
      # inside the heading survives the round-trip.
      class Section < Block
        attribute :level, :integer, default: -> { 1 }
        # `\label{…}` attached to the heading — the anchor `\ref` targets.
        attribute :label, :string
        attribute :inlines, Inline, collection: true, polymorphic_class: true, default: -> { [] }
      end
    end
  end
end
