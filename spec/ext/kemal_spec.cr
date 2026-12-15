require "../spec_helper"

private def request(content_type : String?)
  headers = HTTP::Headers.new
  headers["Content-Type"] = content_type if content_type
  HTTP::Request.new("PATCH", "/", headers)
end

describe "#request_json?" do
  it "returns true for `application/json`" do
    request_json?(request("application/json")).should be_true
  end

  it "ignores the parameters and the case" do
    request_json?(request("Application/JSON; charset=utf-8")).should be_true
  end

  it "returns true for the `+json` structured syntax suffix types" do
    request_json?(request("application/merge-patch+json")).should be_true
  end

  it "returns false for other media types" do
    request_json?(request("application/x-www-form-urlencoded")).should be_false
    request_json?(request("text/json+plain")).should be_false
  end

  it "returns false without `Content-Type`" do
    request_json?(request(nil)).should be_false
  end
end
