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

    it "responds with the exception page to other requests" do
      response = handle_error(accept: nil) { |ctx| Kemal::Exceptions::RouteNotFound.new(ctx) }
      response.status.should eq HTTP::Status::NOT_FOUND
      response.content_type.should eq "text/html"
      response.body.should contain "Not Found"
    end
  end

  context "with an error raised by a route" do
    it "responds with a JSON error and the mapped status to JSON requests" do
      response = handle_error { GPhoto2::Web::BadRequestError.new("Width must be positive") }
      response.status.should eq HTTP::Status::BAD_REQUEST
      response.content_type.should eq "application/json"
      response.body.should eq %({"error":{"message":"Width must be positive"}})
    end

    it "responds with a JSON error with the code to JSON requests for gphoto2 errors" do
      response = handle_error { GPhoto2::Error.new("File not found", LibGPhoto2::GP_ERROR_FILE_NOT_FOUND) }
      response.status.should eq HTTP::Status::NOT_FOUND
      response.content_type.should eq "application/json"
      response.body.should eq %({"error":{"message":"File not found","code":-108}})
    end

    it "sends `Retry-After` for a busy camera" do
      response = handle_error { GPhoto2::Web::CameraBusyError.new }
      response.status.should eq HTTP::Status::SERVICE_UNAVAILABLE
      response.headers["Retry-After"]?.should eq "1"
    end

    it "sends `Retry-After` for a camera claimed by another process" do
      response = handle_error { GPhoto2::Error.new("Could not claim the USB device", LibGPhoto2::GP_ERROR_IO_USB_CLAIM) }
      response.status.should eq HTTP::Status::SERVICE_UNAVAILABLE
      response.headers["Retry-After"]?.should eq "5"
    end

    it "doesn't send `Retry-After` for other errors" do
      response = handle_error { GPhoto2::Web::CameraNotFoundError.new }
      response.headers["Retry-After"]?.should be_nil
    end

    it "responds with the exception page and the mapped status to other requests" do
      response = handle_error(accept: nil) { GPhoto2::Web::WidgetNotFoundError.new("foo") }
      response.status.should eq HTTP::Status::NOT_FOUND
      response.content_type.should eq "text/html"
      response.body.should contain "Widget not found: foo"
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

      it "responds with the exception page to other requests" do
        response = handle_error(accept: nil) { |ctx| error.call(ctx) }
        response.status.should eq status
        response.content_type.should eq "text/html"
        response.body.should contain message
      end
    end
  end
end
