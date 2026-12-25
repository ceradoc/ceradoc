# frozen_string_literal: true

module Ceradoc
  module Latex
    module Model
      # Root of the typed LaTeX model.
      #
      # `type` is the wire discriminator only (see Serialization): it is
      # derived from the class, never set by hand, and no code branches on
      # it — branching is class dispatch.
      class Base < Lutaml::Model::Serializable
        attribute :type, :string, default: -> { Ceradoc::Latex::Model.demodulized_name(self.class) }
      end
    end
  end
end
