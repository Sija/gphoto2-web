require "../../spec_helper"

# Runs a request through `Kemal::ExceptionHandler`, with the next handler
# raising the error returned by the given block, and returns the response.
private def handle_error(accept : String? = "application/json", &block : HTTP::Server::Context -> Exception)
  io = IO::Memory.new
  headers = HTTP::Headers.new
  headers["Accept"] = accept if accept
  request = HTTP::Request.new("GET", "/", headers)
  response = HTTP::Server::Response.new(io)
  context = HTTP::Server::Context.new(request, response)

  handler = Kemal::ExceptionHandler.new
  handler.next = ->(ctx : HTTP::Server::Context) { raise block.call(ctx) }
  handler.call(context)
  response.close

  HTTP::Client::Response.from_io(io.rewind)
end

describe "error handlers" do
  context "with a route not found" do
    it "responds with a JSON error to JSON requests" do
      response = handle_error { |ctx| Kemal::Exceptions::RouteNotFound.new(ctx) }
      response.status.should eq HTTP::Status::NOT_FOUND
      response.content_type.should eq "application/json"
      response.body.should eq %({"error":{"message":"Not Found"}})
    end
  end

  {
    {HTTP::Status::BAD_REQUEST, "Bad Request", ->(_ctx : HTTP::Server::Context) { Kemal::Exceptions::BadRequest.new.as(Exception) }},
    {HTTP::Status::METHOD_NOT_ALLOWED, "Method Not Allowed", ->(ctx : HTTP::Server::Context) { Kemal::Exceptions::MethodNotAllowed.new(ctx, ["GET"]).as(Exception) }},
    {HTTP::Status::PAYLOAD_TOO_LARGE, "Payload Too Large", ->(_ctx : HTTP::Server::Context) { Kemal::Exceptions::PayloadTooLarge.new.as(Exception) }},
  }.each do |status, message, error|
    context "with #{status.code} raised by Kemal" do
      it "responds with a JSON error to JSON requests" do
        response = handle_error { |ctx| error.call(ctx) }
        response.status.should eq status
        response.content_type.should eq "application/json"
        response.body.should eq %({"error":{"message":"#{message}"}})
      end

      it "responds with a plain text error to other requests" do
        response = handle_error(accept: nil) { |ctx| error.call(ctx) }
        response.status.should eq status
        response.content_type.should eq "text/plain"
        response.body.should eq message
      end
    end
  end
end
