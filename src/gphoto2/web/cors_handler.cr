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

    # Methods used by the routes, besides the ones always allowed (`GET`, `HEAD` and `POST`).
    ALLOWED_METHODS = %w[GET HEAD PUT PATCH DELETE]

    # Response headers set by the routes, besides the ones always exposed
    # (i.e. `Content-Type` or `Content-Length`).
    EXPOSED_HEADERS = %w[Accept-Ranges Content-Disposition Content-Range Last-Modified Retry-After Vary]

    # Origins allowed to make the requests, in their normalized form (see `.normalize_origin`).
    getter origins : Set(String)

    # How long the browsers can cache the preflight responses.
    getter max_age : Time::Span

    def initialize(origins : Enumerable(String), @max_age : Time::Span = 1.day)
      @origins = origins.to_set do |origin|
        origin == ANY_ORIGIN ? origin : self.class.normalize_origin(origin)
      end
    end

    # Returns the *origin* in its serialized form, as sent by the browsers
    # in the `Origin` header (i.e. `http://localhost:3000`).
    #
    # Raises `ArgumentError` if the *origin* isn't a valid one.
    def self.normalize_origin(origin : String) : String
      uri = URI.parse(origin.strip)

      scheme = uri.scheme
      host = uri.host.presence
      valid = scheme && host && uri.path.in?("", "/") &&
              uri.query.nil? && uri.fragment.nil? && uri.user.nil?

      unless valid && scheme && host
        raise ArgumentError.new("Invalid CORS origin: #{origin.inspect}")
      end

      String.build do |io|
        io << scheme.downcase << "://" << host.downcase
        io << ':' << uri.port if uri.port && uri.port != URI.default_port(scheme.downcase)
      end
    end

    # Returns `true` if any origin is allowed.
    def any_origin? : Bool
      origins.includes?(ANY_ORIGIN)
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
        response.headers["Access-Control-Expose-Headers"] = EXPOSED_HEADERS.join(", ")
        call_next(context)
      end
    end

    private def preflight?(request) : Bool
      request.method == "OPTIONS" &&
        request.headers.has_key?("Access-Control-Request-Method")
    end

    private def respond_to_preflight(request, response) : Nil
      response.headers["Access-Control-Allow-Methods"] = ALLOWED_METHODS.join(", ")

      Kemal::Utils.append_vary(response.headers, "Access-Control-Request-Headers")
      if headers = request.headers["Access-Control-Request-Headers"]?.presence
        response.headers["Access-Control-Allow-Headers"] = headers
      end
      response.headers["Access-Control-Max-Age"] = max_age.total_seconds.to_i.to_s

      response.status = :no_content
    end
  end
end
