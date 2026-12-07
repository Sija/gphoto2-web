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

    # Methods used by the routes.
    ALLOWED_METHODS = %w[GET HEAD PUT PATCH DELETE].join(", ")

    # Response headers set by the routes, besides the ones always exposed
    # (i.e. `Content-Type` or `Content-Length`).
    EXPOSED_HEADERS = %w[Accept-Ranges Content-Disposition Content-Range Last-Modified Retry-After].join(", ")

    # Origins allowed to make the requests, in their normalized form (see `.normalize_origin`).
    getter origins : Set(String)

    # How long the browsers can cache the preflight responses.
    getter max_age : Time::Span

    # Returns `true` if any origin is allowed.
    getter? any_origin : Bool

    @max_age_header : String

    # Raises `ArgumentError` if the *origins* are empty, invalid,
    # or mix `ANY_ORIGIN` with the specific ones.
    def initialize(origins : Enumerable(String), @max_age : Time::Span = 1.day)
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
      uri = URI.parse(origin.strip)

      if (scheme = uri.scheme) && (host = uri.host.presence) && host.ascii_only? &&
         uri.path.in?("", "/") && uri.query.nil? && uri.fragment.nil? && uri.user.nil?
        scheme = scheme.downcase
        port = uri.port

        return String.build do |io|
          io << scheme << "://" << host.downcase
          io << ':' << port if port && port != URI.default_port(scheme)
        end
      end

      message = "Invalid CORS origin: #{origin.inspect}"
      message += " (use its punycode form)" if host && !host.ascii_only?
      raise ArgumentError.new(message)
    end

    # Returns `true` if the requests from the given *origin* are allowed.
    def allowed?(origin : String) : Bool
      any_origin? || origins.includes?(origin.downcase)
    end

    def call(context : HTTP::Server::Context)
      request, response = context.request, context.response

      # Responses differ depending on the origin, unless any is allowed
      Kemal::Utils.append_vary(response.headers, "Origin") unless any_origin?

      origin = request.headers["Origin"]?
      unless origin && allowed?(origin)
        return call_next(context)
      end

      response.headers["Access-Control-Allow-Origin"] =
        any_origin? ? ANY_ORIGIN : origin

      if preflight?(request)
        respond_to_preflight(request, response)
      else
        response.headers["Access-Control-Expose-Headers"] = EXPOSED_HEADERS
        call_next(context)
      end
    end

    private def preflight?(request) : Bool
      request.method == "OPTIONS" &&
        request.headers.has_key?("Access-Control-Request-Method")
    end

    private def respond_to_preflight(request, response) : Nil
      response.headers["Access-Control-Allow-Methods"] = ALLOWED_METHODS

      Kemal::Utils.append_vary(response.headers, "Access-Control-Request-Headers")
      if headers = request.headers["Access-Control-Request-Headers"]?.presence
        response.headers["Access-Control-Allow-Headers"] = headers
      end
      response.headers["Access-Control-Max-Age"] = @max_age_header
      # Set by `Kemal::InitHandler`, while there's no body to describe
      response.headers.delete("Content-Type")

      response.status = :no_content
    end
  end
end
