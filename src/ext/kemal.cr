# Defines a route for the `HEAD` method, which Kemal supports, yet provides no DSL for.
def head(path : String, &block : HTTP::Server::Context -> _)
  raise Kemal::Exceptions::InvalidPathStartException.new("head", path) unless Kemal::Utils.path_starts_with_slash?(path)
  Kemal::RouteHandler::INSTANCE.add_route("HEAD", path, &block)
end

def restore_headers_on_exception(response, &)
  prev_headers = response.headers.clone
  begin
    yield response
  rescue ex
    # Headers already sent can't be taken back, while keeping them intact
    # lets `Kemal::ExceptionHandler` close the connection when the response
    # body is incomplete (i.e. falls short of the promised `Content-Length`)
    unless response.headers_sent?
      response.headers.clear
      prev_headers.each do |key, value|
        response.headers[key] = value
      end
    end
    raise ex
  end
end

def send_json(env, object) : Nil
  restore_headers_on_exception(env.response) do |response|
    response.content_type = "application/json"
    response << object.to_json
  end
end

def send_html(env, object) : Nil
  restore_headers_on_exception(env.response) do |response|
    response.content_type = "text/html; charset=utf-8"
    response << object.to_s
  end
end

def send_204(env) : Nil
  env.response.status = :no_content
end

def request_accepts?(request, content_type)
  request.headers["Accept"]?.try &.split(',', remove_empty: true) do |accepts|
    accepts = accepts.strip
    if idx = accepts.index(';')
      accepts = accepts[...idx]
    end
    if accepts.compare(content_type, case_insensitive: true).zero?
      return true
    end
  end
  false
end

def request_accepts_json?(request)
  request_accepts?(request, "application/json")
end

# Returns whether the *request* body is JSON, as told by `Kemal::ParamParser`
# (`application/json`, or a structured syntax suffix type, i.e. `application/ld+json`),
# which otherwise leaves the JSON params (`env.params.json`) empty.
#
# NOTE: Mirrors the private `Kemal::ParamParser#json_body?`, so it has to be
# kept in sync with it when upgrading Kemal.
def request_json?(request) : Bool
  return false unless content_type = request.headers["Content-Type"]?

  media_type = content_type.split(';', 2)[0].strip.downcase
  media_type == "application/json" ||
    (media_type.starts_with?("application/") && media_type.ends_with?("+json"))
end
