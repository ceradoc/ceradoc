# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # `preamble — a backtick-prefixed document directive. The corpus uses
      # one spelling, which marks everything before the first section as
      # front matter; the spelling is carried as data.
      class Preamble < Base
        attribute :directive, :string, default: 'preamble'
      end
    end
  end
end
