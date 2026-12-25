# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # A bracketed block attribute line — `[appendix,obligation=normative]`,
      # `[%inline-header]`, `[cols="<,^,^,^,^"]`, `[source,ruby]`, `[stem]`.
      # Kept verbatim: it is the AsciiDoc-inherited styling channel, and the
      # following block owns its interpretation.
      class BlockAttribute < Base
        attribute :text, :string
      end
    end
  end
end
