# frozen_string_literal: true

module Ceradoc
  # Ractor support for the context-enclosure architecture.
  #
  # Everything mutable Ceradoc needs lives in a {Context} (formats,
  # hooks, configuration, lint rules, validation schema) — a Context
  # built inside any Ractor is complete on its own, so no operating
  # state crosses a Ractor boundary. Two Ruby-level details remain:
  #
  # * Global READ-ONLY content (frozen tables, model classes, sealed
  #   grammar artifacts) is shared by every Ractor.
  # * Derived caches that are expensive to rebuild but carry no
  #   user-visible state (a loaded extension handle, a parsed grammar
  #   artifact, native engine handles) live in per-Ractor storage:
  #   +Ractor.current[]+ is isolated per Ractor but shared across all
  #   fibers in that Ractor, so every Ractor gets its own copy while
  #   fibers within a Ractor share the cache.
  # * A method defined with +define_method+ is callable from other
  #   Ractors only when its defining Proc is shareable; use
  #   {define_shareable_method} for such definitions.
  module RactorSupport
    STORE_KEY = :ceradoc_ractor_local
    UNDEFINED = Object.new.freeze
    private_constant :UNDEFINED

    class << self
      # True in the main Ractor, and on runtimes without Ractor.
      def main_ractor?
        return true unless defined?(::Ractor)

        return ::Ractor.main? if RUBY_VERSION >= '3.4'

        ::Ractor.current.equal?(::Ractor.main)
      end

      # Deep-freeze +value+ so every Ractor can read it. Returns nil
      # when the value cannot be made shareable (a Proc capturing
      # unshareable state, an IO, ...).
      def shareable_copy(value)
        return value unless defined?(::Ractor)

        ::Ractor.make_shareable(value)
      rescue StandardError
        nil
      end

      # Make +block+ shareable so a method defined from it can be
      # called from non-main Ractors. Falls back to the plain block
      # when it captures unshareable state.
      def shareable_proc(block)
        return block unless defined?(::Ractor)

        ::Ractor.make_shareable(block)
      rescue StandardError
        block
      end

      # Define a method whose defining Proc is shareable.
      def define_shareable_method(target, name, &block)
        target.define_method(name, shareable_proc(block))
      end

      # The value stored under +key+ for the current Ractor, computing
      # and storing it with the block (or +default+) on first access.
      def fetch(key, default = UNDEFINED)
        bag = local_store
        return bag[key] if bag.key?(key)

        bag[key] = default.equal?(UNDEFINED) ? yield : default
      end

      # Store +value+ under +key+ for the current Ractor.
      def store(key, value)
        local_store[key] = value
      end

      private

      def local_store
        if defined?(::Ractor)
          ::Ractor.current[STORE_KEY] ||= {}
        else
          Thread.current.thread_variable_get(STORE_KEY) ||
            Thread.current.thread_variable_set(STORE_KEY, {})
        end
      end
    end
  end
end
