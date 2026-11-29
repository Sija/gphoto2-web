module GPhoto2::Web
  # Inclusive range of bytes, as requested via the `Range` HTTP header.
  #
  # ```
  # ranges = ByteRange.parse("bytes=0-99", 1000)
  # ranges # => [GPhoto2::Web::ByteRange(@first=0, @last=99)]
  #
  # ranges.first.size                # => 100
  # ranges.first.content_range(1000) # => "bytes 0-99/1000"
  # ```
  record ByteRange, first : UInt64, last : UInt64 do
    # Returns the number of bytes within the range.
    def size : UInt64
      last - first + 1
    end

    # Returns the `Content-Range` header value for the range
    # of a representation *total* bytes long.
    def content_range(total : UInt64) : String
      "bytes #{first}-#{last}/#{total}"
    end

    # Parses the `Range` header *value* (see RFC 9110 §14.1.2) into
    # the satisfiable ranges of a representation *total* bytes long,
    # clamped to its size.
    #
    # Returns `nil` if the header is to be ignored (i.e. it uses a unit
    # other than `bytes`, or is malformed), or an empty array if none
    # of the ranges is satisfiable (calling for a `416` response).
    def self.parse(value : String, total : Int) : Array(ByteRange)?
      total = total.to_u64

      unit, separator, specs = value.partition('=')
      return if separator.empty?
      return unless unit.compare("bytes", case_insensitive: true).zero?

      ranges = [] of ByteRange
      present = false

      specs.split(',') do |spec|
        # Empty list elements are ignored (RFC 9110 §5.6.1.2)
        next if (spec = spec.strip).empty?
        present = true

        spec = parse_spec(spec) || return
        if range = resolve(spec, total)
          ranges << range
        end
      end

      ranges if present
    end

    # Merges the overlapping or adjoining *ranges* (see RFC 9110 §14.2),
    # returning them sorted by their first byte (leaving *ranges* intact).
    #
    # ```
    # ranges = ByteRange.parse("bytes=100-199, 0-99, 500-", 1000).not_nil!
    # ByteRange.coalesce(ranges) # => [ByteRange(0, 199), ByteRange(500, 999)]
    # ```
    def self.coalesce(ranges : Enumerable(ByteRange)) : Array(ByteRange)
      ranges.sort_by(&.first).reduce([] of ByteRange) do |merged, range|
        last = merged.last?
        # Written so that `last.last + 1` can't overflow
        if last && (range.first <= last.last || range.first - last.last == 1)
          merged[-1] = new(last.first, Math.max(last.last, range.last))
        else
          merged << range
        end
        merged
      end
    end

    # Range-spec of `first-last` (or `first-`, up to the end, when *last* is `nil`).
    private record IntSpec, first : UInt64, last : UInt64?

    # Range-spec of `-length`, for the last *length* bytes.
    private record SuffixSpec, length : UInt64

    # Parses a single range-spec, returning `nil` if it's malformed.
    private def self.parse_spec(spec : String) : IntSpec | SuffixSpec?
      first, dash, last = spec.partition('-')
      return if dash.empty?

      if first.empty?
        length = parse_position(last) || return
        return SuffixSpec.new(length)
      end

      first = parse_position(first) || return
      return IntSpec.new(first, nil) if last.empty?

      last = parse_position(last) || return
      IntSpec.new(first, last) unless last < first
    end

    # Resolves the *spec* against the representation *total* bytes long,
    # returning the range clamped to its size, or `nil` if it's unsatisfiable.
    private def self.resolve(spec : IntSpec, total : UInt64) : ByteRange?
      return if spec.first >= total
      new(spec.first, Math.min(spec.last || UInt64::MAX, total - 1))
    end

    # :ditto:
    private def self.resolve(spec : SuffixSpec, total : UInt64) : ByteRange?
      return if spec.length.zero? || total.zero?
      new(total - Math.min(spec.length, total), total - 1)
    end

    # Positions too large to fit are clamped, which makes them
    # either unsatisfiable (when first) or reaching the end (when last).
    private def self.parse_position(digits : String) : UInt64?
      return if digits.empty? || !digits.each_char.all?(&.ascii_number?)
      digits.to_u64? || UInt64::MAX
    end
  end
end
