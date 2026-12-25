# frozen_string_literal: true

module Ceradoc
  module Rst
    module Model
      # A hyperlink reference. `target` is set for the embedded-URI form
      # (`` `text <uri>`_ ``); a phrase reference (`` `text`_ ``) resolves
      # its target through a named target instead.
      class Reference < Base
        attribute :text, :string
        attribute :target, :string
        # True for the anonymous double-underscore form (`` `text`__ ``).
        attribute :anonymous, :boolean, default: -> { false }
        attribute :children, Base, collection: true, default: []

        key_value do
          map 'text', to: :text
          map 'target', to: :target
          map 'anonymous', to: :anonymous, render_default: true
          map 'children', to: :children, polymorphic: POLYMORPHIC
        end
      end
    end
  end
end
