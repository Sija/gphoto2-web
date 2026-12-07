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

    it "supports IPv6 hosts, compressing them as the browsers do" do
      {
        "http://[::1]:3000"             => "http://[::1]:3000",
        "http://[0:0:0:0:0:0:0:1]:3000" => "http://[::1]:3000",
        "http://[FE80:0000::0001]"      => "http://[fe80::1]",
        "http://[1:0:0:2:0:0:0:3]"      => "http://[1:0:0:2::3]",
        "http://[1:0:0:2:0:0:3:4]"      => "http://[1::2:0:0:3:4]",
        "http://[1:0:0:0:0:0:0:0]"      => "http://[1::]",
        "http://[0:0:0:0:0:0:0:0]"      => "http://[::]",
        "http://[1:2:3:4:5:6:7:8]"      => "http://[1:2:3:4:5:6:7:8]",
        "http://[1:2:3:0:5:6:7:8]"      => "http://[1:2:3:0:5:6:7:8]",
        "http://[::ffff:192.168.0.1]"   => "http://[::ffff:c0a8:1]",
      }.each do |origin, expected|
        CORSHandler.normalize_origin(origin).should eq(expected)
      end
    end

    it "supports IPv4 hosts in dotted-decimal form" do
      CORSHandler.normalize_origin("http://127.0.0.1:3000").should eq("http://127.0.0.1:3000")
      CORSHandler.normalize_origin("http://192.168.0.1.").should eq("http://192.168.0.1")
    end

    it "keeps the non-HTTP schemes intact" do
      CORSHandler.normalize_origin("chrome-extension://abcdef").should eq("chrome-extension://abcdef")
    end

    it "raises on non-ASCII hosts, as the browsers send them in punycode" do
      expect_raises(ArgumentError, /punycode/) do
        CORSHandler.normalize_origin("http://bücher.de")
      end
    end

    it "raises on invalid origins" do
      [
        "example.com", "localhost:3000", "http://", "http://example.com/path",
        "http://example.com?q", "http://u@example.com", "http://example.com:abc",
        "http://example.com:0", "http://example.com:99999", "http://[::1", "http://exa mple.com",
        "http://[:::]", "http://[1::2::3]", "http://[1:2:3:4:5:6:7:8:9]",
        "http://127.1", "http://127.000.0.1", "http://0x7f.0.0.1", "http://256.0.0.1", "http://example.123",
      ].each do |origin|
        expect_raises(ArgumentError, /Invalid CORS origin/) do
          CORSHandler.normalize_origin(origin)
        end
      end
    end
  end

  describe ".parse" do
    it "parses the comma-separated list" do
      CORSHandler.parse(" http://localhost:5173,, https://example.com/ ").origins
        .should eq(Set{"http://localhost:5173", "https://example.com"})
    end

    it "passes the options through" do
      CORSHandler.parse("*", max_age: 1.hour).max_age.should eq(1.hour)
    end
  end

  describe ".new" do
    it "raises on negative max age" do
      expect_raises(ArgumentError, /can't be negative/) do
        CORSHandler.new(%w[*], max_age: -1.second)
      end
    end

    it "raises on no origins" do
      expect_raises(ArgumentError, /No CORS origins/) do
        CORSHandler.parse(" , ")
      end
    end

    it "raises on `*` mixed with the specific origins" do
      expect_raises(ArgumentError, /can't be mixed/) do
        CORSHandler.new(%w[* http://localhost:5173])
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
      response.headers["Access-Control-Expose-Headers"].should eq("Accept-Ranges, Content-Disposition, Content-Range, Retry-After")
    end

    it "matches the origins verbatim, as serialized by the browsers" do
      response, called = call(handler, headers: HTTP::Headers{"Origin" => "HTTP://LOCALHOST:5173"})

      called.should be_true
      response.headers.has_key?("Access-Control-Allow-Origin").should be_false
    end

    it "answers the preflight requests from the allowed origins" do
      response, called = call(handler, "OPTIONS", preflight_headers("http://localhost:5173", "Content-Type, Range"))

      called.should be_false
      response.status.should eq(HTTP::Status::NO_CONTENT)
      response.headers["Vary"].should eq("Origin, Access-Control-Request-Method, Access-Control-Request-Headers")
      response.headers["Access-Control-Allow-Origin"].should eq("http://localhost:5173")
      response.headers["Access-Control-Allow-Methods"].should eq("PATCH")
      response.headers["Access-Control-Allow-Headers"].should eq("Content-Type, Range")
      response.headers["Access-Control-Max-Age"].should eq("86400")
      response.headers.has_key?("Access-Control-Expose-Headers").should be_false
      response.headers.has_key?("Content-Type").should be_false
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

    it "decorates the requests without `Origin` too, so that their cached responses are fine for the CORS requests" do
      response, called = call(handler)

      called.should be_true
      response.headers.has_key?("Vary").should be_false
      response.headers["Access-Control-Allow-Origin"].should eq("*")
      response.headers["Access-Control-Expose-Headers"].should eq("Accept-Ranges, Content-Disposition, Content-Range, Retry-After")
    end

    it "passes the `OPTIONS` requests without `Origin` through" do
      response, called = call(handler, "OPTIONS", HTTP::Headers{"Access-Control-Request-Method" => "PATCH"})

      called.should be_true
      response.headers["Access-Control-Allow-Origin"].should eq("*")
      response.headers.has_key?("Access-Control-Allow-Methods").should be_false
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
