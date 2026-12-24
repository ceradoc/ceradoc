# frozen_string_literal: true

module Ceradoc
  # Native-language markup input normalization (#81). Maps native-keyboard
  # punctuation to canonical ASCII markup in markup positions; literal prose
  # punctuation and verbatim block content are preserved.
  module NativeMarkup
    class Error < Ceradoc::Error; end
    class UnknownProfileError < Error; end

    autoload :Normalizer, "#{__dir__}/native_markup/normalizer"
    autoload :Profile, "#{__dir__}/native_markup/profile"

    module Profiles
      autoload :Cjk, "#{__dir__}/native_markup/profiles/cjk"
    end

    class << self
      def normalize(text, format:, profile:)
        resolved = resolve(profile)
        return text.to_s unless resolved

        Normalizer.new(profile: resolved, format: format).call(text.to_s)
      end

      def resolve(profile)
        case profile
        when nil then nil
        when Profile then profile
        when Symbol, String
          resolve_name(profile.to_s)
        else
          raise UnknownProfileError, "Unknown native markup profile: #{profile.inspect}"
        end
      end

      private

      def resolve_name(name)
        return nil if name.empty? || name == 'canonical'

        const_name = name.split(/[-_]/).map(&:capitalize).join
        raise UnknownProfileError, "Unknown native markup profile: #{name.inspect}" unless Profiles.const_defined?(const_name, false)

        Profiles.const_get(const_name, false).new
      end
    end
  end
end
