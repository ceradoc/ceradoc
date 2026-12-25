# frozen_string_literal: true

require 'zlib'

module Ceradoc
  module Odt
    # Minimal pure-Ruby ZIP reader for ODT packages (OPC ZIP container).
    # Reads the central directory and inflates stored/deflated entries
    # without adding a dependency.
    class Package
      EOCD_SIGNATURE = "PK\x05\x06".b.freeze
      CD_SIGNATURE = "PK\x01\x02".b.freeze
      LOCAL_SIGNATURE = "PK\x03\x04".b.freeze

      class FormatError < Ceradoc::Odt::Error; end
      class PasswordError < Ceradoc::Odt::Error; end

      Entry = Struct.new(:name, :compression, :compressed_size, :uncompressed_size,
                         :offset, :flags, keyword_init: true)

      attr_reader :entries

      def initialize(bytes)
        @bytes = bytes.to_s.b
        @entries = read_directory
      end

      def names
        @entries.keys
      end

      def encrypted?
        @entries.each_value.any? { |entry| entry.flags.allbits?(1) }
      end

      def read(name)
        entry = @entries[name] || @entries[name.to_s.delete_prefix('/')]
        return nil unless entry
        raise PasswordError, 'encrypted ZIP entry' if entry.flags.allbits?(1)

        data = entry_bytes(entry)
        case entry.compression
        when 0 then data
        when 8 then Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(data)
        else raise FormatError, "unsupported ZIP compression method #{entry.compression}"
        end
      rescue Zlib::Error => e
        raise FormatError, "corrupt ZIP entry #{name}: #{e.message}"
      end

      private

      def read_directory
        eocd = @bytes.rindex(EOCD_SIGNATURE)
        raise FormatError, 'missing ZIP end-of-central-directory record' unless eocd

        _entries_disk, total_entries, _cd_size, cd_offset = @bytes[eocd + 8, 12].unpack('vvVV')
        entries = {}
        cursor = cd_offset
        total_entries.times do
          raise FormatError, 'truncated ZIP central directory' unless @bytes[cursor, 4] == CD_SIGNATURE

          fields = @bytes[cursor, 46].unpack('VvvvvvvVVVvvvvvVV')
          name_len = fields[10]
          extra_len = fields[11]
          comment_len = fields[12]
          name = @bytes[cursor + 46, name_len].to_s.force_encoding('UTF-8')
          entries[name] = Entry.new(
            name: name,
            compression: fields[4],
            compressed_size: fields[8],
            uncompressed_size: fields[9],
            offset: fields[16],
            flags: fields[3]
          )
          cursor += 46 + name_len + extra_len + comment_len
        end
        entries
      end

      def entry_bytes(entry)
        raise FormatError, "bad local header for #{entry.name}" unless @bytes[entry.offset, 4] == LOCAL_SIGNATURE

        fields = @bytes[entry.offset, 30].unpack('VvvvvvVVVvv')
        name_len = fields[9]
        extra_len = fields[10]
        data_start = entry.offset + 30 + name_len + extra_len
        @bytes[data_start, entry.compressed_size].to_s
      end
    end
  end
end
