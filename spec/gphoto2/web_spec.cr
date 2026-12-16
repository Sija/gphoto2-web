require "../spec_helper"

private def context(body : String?, content_type : String? = "application/json")
  headers = HTTP::Headers.new
  headers["Content-Type"] = content_type if content_type
  request = HTTP::Request.new("PATCH", "/", headers, body)
  HTTP::Server::Context.new(request, HTTP::Server::Response.new(IO::Memory.new))
end

describe GPhoto2::Web do
  describe ".json_body!" do
    it "returns the JSON params" do
      GPhoto2::Web.json_body!(context(%({"iso": 400}))).should eq({"iso" => 400})
    end

    {
      "an empty body"   => "",
      "an empty object" => "{}",
      "an array"        => %([{"iso": 400}]),
      "a scalar"        => "42",
      "null"            => "null",
    }.each do |description, body|
      it "raises `BadRequestError` for #{description}" do
        expect_raises(GPhoto2::Web::BadRequestError, "Request body must be a non-empty JSON object") do
          GPhoto2::Web.json_body!(context(body))
        end
      end
    end

    it "raises `UnsupportedMediaTypeError` for a non-JSON body" do
      expect_raises(GPhoto2::Web::UnsupportedMediaTypeError, "Request body must be JSON") do
        GPhoto2::Web.json_body!(context("iso=400", "application/x-www-form-urlencoded"))
      end
    end

    it "raises `UnsupportedMediaTypeError` without `Content-Type`" do
      expect_raises(GPhoto2::Web::UnsupportedMediaTypeError) do
        GPhoto2::Web.json_body!(context(%({"iso": 400}), nil))
      end
    end
  end
end
