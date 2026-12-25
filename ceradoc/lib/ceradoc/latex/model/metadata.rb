# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Document-level metadata declared in the preamble. One typed
      # attribute per declaration, so `\documentclass`, `\title`, `\author`
      # and `\date` can never be confused with one another and an
      # unhandled one is visibly absent rather than lost in a string map.
      class Metadata < Base
        attribute :title, :string
        attribute :author, :string
        attribute :date, :string
        attribute :document_class, :string
      end
    end
  end
end
