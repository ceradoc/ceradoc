# frozen_string_literal: true

module Ceradoc
  module Selagraph
    module Model
      # The Selagraph inline layer. One class per construct, in the same file
      # because the layer is one concern (the pattern CoreModel's
      # inline_element.rb uses): every class below is a piece of inline
      # content inside a paragraph, a list item, a heading or a table cell.

      # Plain text.
      class Text < Base
        attribute :text, :string

        def to_s
          text.to_s
        end
      end

      # `{ iso-standard.meta.identifier.docnumber }` — typed interpolation.
      # +path+ is the reference expression, carried verbatim: a dotted path,
      # optionally `this.`-qualified, optionally ending in a call
      # (`{ norm_refs.as_list }`, `{ this.iso-standard.meta.shortref.skip(:edition) }`).
      class Interpolation < Base
        attribute :path, :string

        def segments
          path.to_s.split('.')
        end

        def qualified?
          segments.first == 'this'
        end
      end

      # `<iso-standard.foreword.boilerplate>` — an insertion: the element a
      # module declares, pulled in at this position. Distinguished from a
      # cross-reference lexically — an insertion target is a dotted path.
      class Insertion < Base
        attribute :target, :string
      end

      # `<hdk>` and `<<paddy>>`, `<<iso20483,section 3.1>>` — a
      # cross-reference. Both bracket spellings are the same reference; the
      # corpus uses `<<…>>` for the AsciiDoc-inherited form and `<…>` for the
      # bare Selagraph one.
      class CrossReference < Base
        attribute :target, :string
        attribute :style, :string

        def reference
          target.to_s.split(',').first
        end

        def locality
          parts = target.to_s.split(',', 2)
          parts.size > 1 ? parts[1] : nil
        end
      end

      # `stem:[t_90]` — inline mathematical notation.
      class Stem < Base
        attribute :stem_type, :string, default: 'stem'
        attribute :content, :string
      end

      # `footnote:[…]` — an inline footnote.
      class Footnote < Base
        attribute :note_id, :string
        attribute :content, :string
      end

      # `footnoteref:[defectsmass,…]` — a reference back to a footnote.
      class FootnoteReference < Base
        attribute :target, :string
        attribute :content, :string
      end

      # `[smallcap]#…#` — a role span.
      class RoleSpan < Base
        attribute :role, :string
        attribute :text, :string
        attribute :inlines, Base, collection: true, polymorphic_class: true
      end

      # `&times;` — a character entity.
      class Entity < Base
        attribute :name, :string
      end

      # `\*` — an escaped character.
      class Escape < Base
        attribute :text, :string
      end

      # `*bold*`, `**bold**`.
      class Bold < Base
        attribute :children, Base, collection: true, polymorphic_class: true
      end

      # `_italic_`, `__italic__`.
      class Italic < Base
        attribute :children, Base, collection: true, polymorphic_class: true
      end

      # `` `mono` ``, ` ``mono`` `.
      class Monospace < Base
        attribute :children, Base, collection: true, polymorphic_class: true
      end

      # `^superscript^`.
      class Superscript < Base
        attribute :children, Base, collection: true, polymorphic_class: true
      end

      # `~subscript~`.
      class Subscript < Base
        attribute :children, Base, collection: true, polymorphic_class: true
      end

      # A bare URI.
      class Link < Base
        attribute :target, :string
        attribute :children, Base, collection: true, polymorphic_class: true
      end
    end
  end
end
