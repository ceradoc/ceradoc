# frozen_string_literal: true

module Ceradoc
  module Cham
    # Declarative input alias profile for CHAM inline markers. Kanonical
    # output remains the CHAM `{N}` / `{/N}` syntax; profiles normalize only
    # input marker spellings for keyboard ergonomics.
    class MarkupProfile < Lutaml::Model::Serializable
      attribute :name, :string
      attribute :open_prefix, :string, default: -> { '{' }
      attribute :open_suffix, :string, default: -> { '}' }
      attribute :close_prefix, :string, default: -> { '{/' }
      attribute :close_suffix, :string, default: -> { '}' }

      def self.resolve(profile)
        case profile
        when nil then nil
        when MarkupProfile then profile
        when Symbol, String
          profile.to_s == 'cjk' ? cjk : new(name: profile.to_s)
        else
          raise ArgumentError, "Unknown CHAM markup profile: #{profile.inspect}"
        end
      end

      def self.cjk
        new(name: 'cjk', open_prefix: '【', open_suffix: '】',
            close_prefix: '【/', close_suffix: '】')
      end

      def normalize_markers(text)
        return text if name == 'canonical'

        open_re = /#{Regexp.escape(open_prefix)}(\d+)#{Regexp.escape(open_suffix)}/
        close_re = /#{Regexp.escape(close_prefix)}(\d+)#{Regexp.escape(close_suffix)}/
        text.to_s.gsub(close_re, '{/\1}').gsub(open_re, '{\1}')
      end
    end
  end
end
