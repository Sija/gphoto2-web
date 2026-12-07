require "../../spec_helper"

private alias CORSHandler = GPhoto2::Web::CORSHandler

private def call(handler, method = "GET", headers = HTTP::Headers.new)
  request = HTTP::Request.new(method, "/cameras", headers)
  response = HTTP::Server::Response.new(IO::Memory.new)
  context = HTTP::Server::Context.new(request, response)

  called = false
  handler.next = ->(_context : HTTP::Server::Context) { called = true; nil }
  handler.call(context)

  {response, called}
end

private def preflight_headers(origin, request_headers = nil)
  HTTP::Headers{
    "Origin"                        => origin,
    "Access-Control-Request-Method" => "PATCH",
  }.tap do |headers|
    headers["Access-Control-Request-Headers"] = request_headers if request_headers
  end
end

describe CORSHandler do
  describe ".normalize_origin" do
    it "returns the origin as sent by the browsers" do
      CORSHandler.normalize_origin("http://localhost:5173").should eq("http://localhost:5173")
      CORSHandler.normalize_origin(" HTTPS://Example.COM/ ").should eq("https://example.com")
    end

    it "drops the default port" do
      CORSHandler.normalize_origin("https://example.com:443").should eq("https://example.com")
      CORSHandler.normalize_origin("http://example.com:443").should eq("http://example.com:443")
    end

    it "raises on invalid origins" do
      %w[example.com localhost:3000 http:// http://example.com/path http://example.com?q http://u@example.com].each do |origin|
        expect_raises(ArgumentError, /Invalid CORS origin/) do
          CORSHandler.normalize_origin(origin)
        end
      end
    end
  end

  context "with the given origins" do
    handler = CORSHandler.new(%w[http://localhost:5173 https://Example.com/])

    it "passes the requests without `Origin` through" do
      response, called = call(handler)

      called.should be_true
      response.headers["Vary"].should eq("Origin")
      response.headers.has_key?("Access-Control-Allow-Origin").should be_false
    end

    it "passes the requests from other origins through" do
      response, called = call(handler, headers: HTTP::Headers{"Origin" => "http://evil.com"})

      called.should be_true
      response.headers["Vary"].should eq("Origin")
      response.headers.has_key?("Access-Control-Allow-Origin").should be_false
    end

    it "decorates the requests from the allowed origins" do
      response, called = call(handler, headers: HTTP::Headers{"Origin" => "https://example.com"})

      called.should be_true
      response.headers["Vary"].should eq("Origin")
      response.headers["Access-Control-Allow-Origin"].should eq("https://example.com")
      response.headers["Access-Control-Expose-Headers"].should contain("Content-Range")
    end

    it "answers the preflight requests from the allowed origins" do
      response, called = call(handler, "OPTIONS", preflight_headers("http://localhost:5173", "Content-Type, Range"))

      called.should be_false
      response.status.should eq(HTTP::Status::NO_CONTENT)
      response.headers["Vary"].should eq("Origin, Access-Control-Request-Headers")
      response.headers["Access-Control-Allow-Origin"].should eq("http://localhost:5173")
      response.headers["Access-Control-Allow-Methods"].should eq("GET, HEAD, PUT, PATCH, DELETE")
      response.headers["Access-Control-Allow-Headers"].should eq("Content-Type, Range")
      response.headers["Access-Control-Max-Age"].should eq("86400")
      response.headers.has_key?("Access-Control-Expose-Headers").should be_false
    end

    it "passes the preflight requests from other origins through" do
      response, called = call(handler, "OPTIONS", preflight_headers("http://evil.com"))

      called.should be_true
      response.headers.has_key?("Access-Control-Allow-Origin").should be_false
      response.headers.has_key?("Access-Control-Allow-Methods").should be_false
    end

    it "passes the non-preflight `OPTIONS` requests through" do
      response, called = call(handler, "OPTIONS", HTTP::Headers{"Origin" => "http://localhost:5173"})

      called.should be_true
      response.headers["Access-Control-Allow-Origin"].should eq("http://localhost:5173")
      response.headers.has_key?("Access-Control-Allow-Methods").should be_false
    end
  end

  context "with any origin" do
    handler = CORSHandler.new(%w[*], max_age: 10.minutes)

    it "allows any origin, without varying on it" do
      response, called = call(handler, headers: HTTP::Headers{"Origin" => "http://whatever.com"})

      called.should be_true
      response.headers.has_key?("Vary").should be_false
      response.headers["Access-Control-Allow-Origin"].should eq("*")
    end

    it "answers the preflight requests" do
      response, called = call(handler, "OPTIONS", preflight_headers("http://whatever.com"))

      called.should be_false
      response.status.should eq(HTTP::Status::NO_CONTENT)
      response.headers["Access-Control-Allow-Origin"].should eq("*")
      response.headers.has_key?("Access-Control-Allow-Headers").should be_false
      response.headers["Access-Control-Max-Age"].should eq("600")
    end
  end
end
