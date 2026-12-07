module GPhoto2::Web
  # Adds the [CORS](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/CORS)
  # headers to the responses for the requests coming from the allowed origins,
  # and answers their preflight requests.
  #
  # ```
  # Kemal.config.add_handler GPhoto2::Web::CORSHandler.new(%w[http://localhost:5173])
  # ```
  class CORSHandler
    include HTTP::Handler

    # Allows any origin, when passed as one of the *origins*.
    ANY_ORIGIN = "*"

    # Response headers set by the routes, besides the CORS-safelisted ones,
    # always exposed (i.e. `Content-Type`, `Content-Length` or `Last-Modified`).
    EXPOSED_HEADERS = %w[Accept-Ranges Content-Disposition Content-Range Retry-After].join(", ")

    # Origins allowed to make the requests, in their normalized form (see `.normalize_origin`).
    getter origins : Set(String)

    # How long the browsers can cache the preflight responses.
    getter max_age : Time::Span

    # Returns `true` if any origin is allowed.
    getter? any_origin : Bool

    @max_age_header : String

    # Raises `ArgumentError` if the *origins* are empty, invalid,
    # or mix `ANY_ORIGIN` with the specific ones, or if *max_age* is negative.
    def initialize(origins : Enumerable(String), @max_age : Time::Span = 1.day)
      if max_age.negative?
        raise ArgumentError.new("CORS max age can't be negative: #{max_age}")
      end

      @origins = origins.to_set do |origin|
        origin == ANY_ORIGIN ? origin : self.class.normalize_origin(origin)
      end
      @any_origin = @origins.includes?(ANY_ORIGIN)
      @max_age_header = max_age.total_seconds.to_i.to_s

      if @origins.empty?
        raise ArgumentError.new("No CORS origins given")
      end
      if any_origin? && @origins.size > 1
        raise ArgumentError.new("CORS origin #{ANY_ORIGIN.inspect} can't be mixed with the specific ones")
      end
    end

    # Parses the comma-separated list of *origins* (i.e. `http://localhost:5173, https://example.com`).
    #
    # Raises `ArgumentError` if the *origins* aren't valid (see `#initialize`).
    def self.parse(origins : String, **options) : self
      new(origins.split(',').map(&.strip).reject(&.empty?), **options)
    end

    # Returns the *origin* in its serialized form, as sent by the browsers
    # in the `Origin` header (i.e. `http://localhost:3000`).
    #
    # Raises `ArgumentError` if the *origin* isn't a valid one.
    def self.normalize_origin(origin : String) : String
      uri =
        begin
          URI.parse(origin.strip)
        rescue URI::Error
          raise ArgumentError.new("Invalid CORS origin: #{origin.inspect}")
        end

      scheme, host, port = uri.scheme, uri.host, uri.port

      unless scheme && host && origin?(uri) && (normalized_host = normalize_host(host))
        message = "Invalid CORS origin: #{origin.inspect}"
        message += " (use its punycode form)" if host && !host.ascii_only?
        raise ArgumentError.new(message)
      end
      scheme = scheme.downcase

      String.build do |io|
        io << scheme << "://" << normalized_host
        io << ':' << port if port && port != URI.default_port(scheme)
      end
    end

    # Host name (incl. IPv4 address), or IPv6 address in brackets.
    private HOST_PATTERN = /\A(?:[a-z0-9_-]+(?:\.[a-z0-9_-]+)*\.?|\[[0-9a-f:.]+\])\z/i

    # Host whose last label is a number, which makes the browsers parse it as an IPv4 address
    # (see https://url.spec.whatwg.org/#ends-in-a-number-checker).
    private IPV4_PATTERN = /(?:\A|\.)(?:[0-9]+|0x[0-9a-f]*)\.?\z/i

    # Returns the *host* in the form serialized by the browsers
    # (see https://url.spec.whatwg.org/#host-serializing), or `nil` if it's an invalid
    # IP address, or an IPv4 address in other than dotted-decimal form (i.e. `127.1`).
    private def self.normalize_host(host : String) : String?
      if host.starts_with?('[')
        fields = Socket::IPAddress.parse_v6_fields?(host[1...-1])
        return fields && "[#{serialize_ipv6(fields)}]"
      end

      host = host.downcase
      if host.matches?(IPV4_PATTERN)
        # The browsers also accept the shorthand, octal and hexadecimal forms,
        # which are rejected here instead, not to reimplement their parsing
        host = host.chomp('.')
        return Socket::IPAddress.valid_v4?(host) ? host : nil
      end
      host
    end

    # Serializes the IPv6 address *fields*, compressing the first longest run
    # of (at least two) zeros (see https://url.spec.whatwg.org/#concept-ipv6-serializer).
    private def self.serialize_ipv6(fields : UInt16[8]) : String
      compress_at, compress_size = nil, 1
      run_start = nil
      fields.each_with_index do |field, i|
        if field.zero?
          run_start ||= i
          if (size = i - run_start + 1) > compress_size
            compress_at, compress_size = run_start, size
          end
        else
          run_start = nil
        end
      end

      String.build do |io|
        i = 0
        while i < fields.size
          if i == compress_at
            io << (i.zero? ? "::" : ":")
            i += compress_size
            next
          end
          fields[i].to_s(io, 16)
          io << ':' unless i == fields.size - 1
          i += 1
        end
      end
    end

    # Returns `true` if the *uri* consists of the scheme, host and (optional) port only.
    private def self.origin?(uri : URI) : Bool
      return false unless uri.scheme && (host = uri.host) && host.matches?(HOST_PATTERN)
      return false if (port = uri.port) && !port.in?(1..UInt16::MAX)

      uri.path.in?("", "/") && uri.query.nil? && uri.fragment.nil? && uri.user.nil?
    end

    # Returns `true` if the requests from the given *origin* are allowed.
    #
    # NOTE: The *origin* is compared as is, since the browsers always send it
    # in its serialized form, and compare `Access-Control-Allow-Origin` with it verbatim.
    def allowed?(origin : String) : Bool
      any_origin? || origins.includes?(origin)
    end

    def call(context : HTTP::Server::Context)
      request, response = context.request, context.response

      if any_origin?
        # Set regardless of the `Origin` header, so that the responses don't
        # depend on it, and the ones cached for the requests without it
        # (i.e. made by `<img>`) are fine for the CORS requests too
        response.headers["Access-Control-Allow-Origin"] = ANY_ORIGIN
      else
        # Responses differ depending on the origin
        Kemal::Utils.append_vary(response.headers, "Origin")

        origin = request.headers["Origin"]?
        unless origin && allowed?(origin)
          return call_next(context)
        end
        response.headers["Access-Control-Allow-Origin"] = origin
      end

      if preflight?(request)
        respond_to_preflight(request, response)
      else
        response.headers["Access-Control-Expose-Headers"] = EXPOSED_HEADERS
        call_next(context)
      end
    end

    private def preflight?(request) : Bool
      request.method == "OPTIONS" &&
        request.headers.has_key?("Origin") &&
        request.headers.has_key?("Access-Control-Request-Method")
    end

    # The requested method and headers are allowed as they are, since the origin
    # is trusted already, and the routes respond to the ones they don't support,
    # just as they would to a same-origin request (i.e. with `405 Method Not Allowed`).
    private def respond_to_preflight(request, response) : Nil
      headers = response.headers

      Kemal::Utils.append_vary(headers, "Access-Control-Request-Method")
      if method = request.headers["Access-Control-Request-Method"]?.presence
        headers["Access-Control-Allow-Methods"] = method
      end
      Kemal::Utils.append_vary(headers, "Access-Control-Request-Headers")
      if request_headers = request.headers["Access-Control-Request-Headers"]?.presence
        headers["Access-Control-Allow-Headers"] = request_headers
      end
      headers["Access-Control-Max-Age"] = @max_age_header
      # Set by `Kemal::InitHandler`, while there's no body to describe
      headers.delete("Content-Type")

      response.status = :no_content
    end
  end
end
