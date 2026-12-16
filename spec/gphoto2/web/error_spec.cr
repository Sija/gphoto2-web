require "../../spec_helper"

describe GPhoto2::Web do
  describe ".error_payload" do
    it "returns the message for a generic error" do
      payload = GPhoto2::Web.error_payload(ArgumentError.new("Missing file"))
      payload.to_json.should eq %({"error":{"message":"Missing file"}})
    end

    it "falls back to the status description for a generic error without a message" do
      payload = GPhoto2::Web.error_payload(Exception.new)
      payload.to_json.should eq %({"error":{"message":"Internal Server Error"}})
    end

    it "falls back to the given status description for an error with a blank message" do
      payload = GPhoto2::Web.error_payload(Exception.new(" "), HTTP::Status::BAD_REQUEST)
      payload.to_json.should eq %({"error":{"message":"Bad Request"}})
    end

    it "returns the message and the code for a gphoto2 error" do
      payload = GPhoto2::Web.error_payload(GPhoto2::Error.new("I/O problem", -7))
      payload.to_json.should eq %({"error":{"message":"I/O problem","code":-7}})
    end

    it "falls back to the status description for a gphoto2 error without a message" do
      payload = GPhoto2::Web.error_payload(GPhoto2::Error.new(nil, LibGPhoto2::GP_ERROR_FILE_NOT_FOUND))
      payload.to_json.should eq %({"error":{"message":"Not Found","code":-108}})
    end

    it "returns the message and the code for a gphoto2 context error" do
      cause = GPhoto2::Error.new("I/O problem", -7)
      error = GPhoto2::Context::Error.new("Could not claim the USB device", cause.result, cause)
      payload = GPhoto2::Web.error_payload(error)
      payload.to_json.should eq %({"error":{"message":"Could not claim the USB device","code":-7}})
    end

    it "returns the given message" do
      payload = GPhoto2::Web.error_payload("Not found")
      payload.to_json.should eq %({"error":{"message":"Not found"}})
    end
  end

  describe "HTTPError" do
    it "isn't a `GPhoto2::Exception`" do
      GPhoto2::Web::CameraNotFoundError.new.is_a?(GPhoto2::Exception).should be_false
      GPhoto2::Web::BadRequestError.new.is_a?(GPhoto2::Exception).should be_false
    end
  end

  describe ".as_bad_request" do
    it "returns the value of the block" do
      GPhoto2::Web.as_bad_request { 42 }.should eq 42
    end

    it "re-raises `ArgumentError` as `BadRequestError`, keeping its cause" do
      cause = ArgumentError.new("Invalid name")
      error = expect_raises(GPhoto2::Web::BadRequestError, "Invalid name") do
        GPhoto2::Web.as_bad_request { raise cause }
      end
      error.cause.should be cause
    end

    it "doesn't re-raise other errors" do
      expect_raises(KeyError, "Missing hash key") do
        GPhoto2::Web.as_bad_request { raise KeyError.new(%(Missing hash key: "foo")) }
      end
      expect_raises(GPhoto2::Error, "I/O problem") do
        GPhoto2::Web.as_bad_request { raise GPhoto2::Error.new("I/O problem", LibGPhoto2::GP_ERROR_IO) }
      end
    end
  end

  describe ".error_status" do
    {
      {HTTP::Status::NOT_FOUND, ->(ctx : HTTP::Server::Context) { Kemal::Exceptions::RouteNotFound.new(ctx).as(Exception) }},
      {HTTP::Status::BAD_REQUEST, ->(_ctx : HTTP::Server::Context) { Kemal::Exceptions::BadRequest.new.as(Exception) }},
      {HTTP::Status::BAD_REQUEST, ->(_ctx : HTTP::Server::Context) { Kemal::Exceptions::InvalidQueryRequest.new.as(Exception) }},
      {HTTP::Status::METHOD_NOT_ALLOWED, ->(ctx : HTTP::Server::Context) { Kemal::Exceptions::MethodNotAllowed.new(ctx, ["GET"]).as(Exception) }},
      {HTTP::Status::PAYLOAD_TOO_LARGE, ->(_ctx : HTTP::Server::Context) { Kemal::Exceptions::PayloadTooLarge.new.as(Exception) }},
    }.each do |status, build_error|
      it "returns #{status.code} for `Kemal::Exceptions` errors" do
        context = HTTP::Server::Context.new(
          HTTP::Request.new("GET", "/"),
          HTTP::Server::Response.new(IO::Memory.new))
        error = build_error.call(context)

        GPhoto2::Web.error_status(error).should eq status
      end
    end

    it "returns 409 for a widget without a value" do
      GPhoto2::Web.error_status(GPhoto2::Web::WidgetValuelessError.new("autofocusdrive"))
        .should eq HTTP::Status::CONFLICT
    end

    it "returns 409 for a read-only widget" do
      GPhoto2::Web.error_status(GPhoto2::Web::WidgetReadOnlyError.new("serialnumber"))
        .should eq HTTP::Status::CONFLICT
    end

    it "returns 415 for an unsupported media type" do
      GPhoto2::Web.error_status(GPhoto2::Web::UnsupportedMediaTypeError.new)
        .should eq HTTP::Status::UNSUPPORTED_MEDIA_TYPE
    end

    it "returns 503 for a busy camera" do
      GPhoto2::Web.error_status(GPhoto2::Web::CameraBusyError.new)
        .should eq HTTP::Status::SERVICE_UNAVAILABLE
    end

    it "returns 404 for a missing camera" do
      GPhoto2::Web.error_status(GPhoto2::Web::CameraNotFoundError.new)
        .should eq HTTP::Status::NOT_FOUND
    end

    it "returns 404 for a missing widget" do
      GPhoto2::Web.error_status(GPhoto2::Web::WidgetNotFoundError.new("foo"))
        .should eq HTTP::Status::NOT_FOUND
    end

    {% for code in %w[GP_ERROR_CAMERA_BUSY GP_ERROR_IO_USB_CLAIM GP_ERROR_IO_LOCK] %}
      it "returns 503 for a gphoto2 error with code `{{ code.id }}`" do
        error = GPhoto2::Error.new("Whatever", LibGPhoto2::{{ code.id }})
        GPhoto2::Web.error_status(error).should eq HTTP::Status::SERVICE_UNAVAILABLE
      end
    {% end %}

    it "returns 504 for a gphoto2 error with code `GP_ERROR_TIMEOUT`" do
      error = GPhoto2::Error.new("Timeout", LibGPhoto2::GP_ERROR_TIMEOUT)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::GATEWAY_TIMEOUT
    end

    {% for code in %w[GP_ERROR_DIRECTORY_NOT_FOUND GP_ERROR_FILE_NOT_FOUND] %}
      it "returns 404 for a gphoto2 error with code `{{ code.id }}`" do
        error = GPhoto2::Error.new("Whatever", LibGPhoto2::{{ code.id }})
        GPhoto2::Web.error_status(error).should eq HTTP::Status::NOT_FOUND
      end
    {% end %}

    it "relies on the code of a gphoto2 context error, not its message" do
      cause = GPhoto2::Error.new("File not found", LibGPhoto2::GP_ERROR_FILE_NOT_FOUND)
      error = GPhoto2::Context::Error.new("No such object", cause.result, cause)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::NOT_FOUND
    end

    it "returns 400 for invalid request parameters" do
      GPhoto2::Web.error_status(GPhoto2::Web::BadRequestError.new("Width must be an integer"))
        .should eq HTTP::Status::BAD_REQUEST
    end

    it "returns 500 for invalid arguments and missing keys not raised for request parameters" do
      GPhoto2::Web.error_status(ArgumentError.new("Negative size"))
        .should eq HTTP::Status::INTERNAL_SERVER_ERROR
      GPhoto2::Web.error_status(KeyError.new(%(Missing hash key: "foo")))
        .should eq HTTP::Status::INTERNAL_SERVER_ERROR
    end

    {% for code in %w[GP_ERROR_BAD_PARAMETERS GP_ERROR_PATH_NOT_ABSOLUTE] %}
      it "returns 500 for a gphoto2 error with code `{{ code.id }}`" do
        error = GPhoto2::Error.new("Whatever", LibGPhoto2::{{ code.id }})
        GPhoto2::Web.error_status(error).should eq HTTP::Status::INTERNAL_SERVER_ERROR
      end
    {% end %}

    {% for code in %w[GP_ERROR_DIRECTORY_EXISTS GP_ERROR_FILE_EXISTS] %}
      it "returns 409 for a gphoto2 error with code `{{ code.id }}`" do
        error = GPhoto2::Error.new("Whatever", LibGPhoto2::{{ code.id }})
        GPhoto2::Web.error_status(error).should eq HTTP::Status::CONFLICT
      end
    {% end %}

    it "returns 501 for a gphoto2 error with code `GP_ERROR_NOT_SUPPORTED`" do
      error = GPhoto2::Error.new("Unsupported operation", LibGPhoto2::GP_ERROR_NOT_SUPPORTED)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::NOT_IMPLEMENTED
    end

    it "returns 507 for a gphoto2 error with code `GP_ERROR_NO_SPACE`" do
      error = GPhoto2::Error.new("Not enough space", LibGPhoto2::GP_ERROR_NO_SPACE)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::INSUFFICIENT_STORAGE
    end

    it "returns 500 for a gphoto2 error with code `GP_ERROR_MODEL_NOT_FOUND`" do
      error = GPhoto2::Error.new("Unknown model", LibGPhoto2::GP_ERROR_MODEL_NOT_FOUND)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::INTERNAL_SERVER_ERROR
    end

    it "returns 500 for other gphoto2 errors" do
      error = GPhoto2::Error.new("I/O problem", LibGPhoto2::GP_ERROR_IO)
      GPhoto2::Web.error_status(error).should eq HTTP::Status::INTERNAL_SERVER_ERROR
    end

    it "returns 500 for generic errors, even when mentioning \"not found\"" do
      GPhoto2::Web.error_status(Exception.new("Library not found"))
        .should eq HTTP::Status::INTERNAL_SERVER_ERROR
    end
  end

  describe ".report_error?" do
    it "can be used as `Raven::Configuration#should_capture`" do
      config = Raven::Configuration.new
      config.should_capture = ->GPhoto2::Web.report_error?(Exception | String)
      config.should_capture.try(&.call(GPhoto2::Web::CameraBusyError.new)).should be_false
      config.should_capture.try(&.call(Exception.new("Oops"))).should be_true
    end

    it "returns true for messages" do
      GPhoto2::Web.report_error?("Something happened").should be_true
    end

    it "returns true for unexpected errors" do
      GPhoto2::Web.report_error?(Exception.new("Oops")).should be_true
      GPhoto2::Web.report_error?(GPhoto2::Error.new("I/O problem", LibGPhoto2::GP_ERROR_IO)).should be_true
    end

    it "returns false for errors caused by the client" do
      GPhoto2::Web.report_error?(GPhoto2::Web::CameraNotFoundError.new).should be_false
      GPhoto2::Web.report_error?(GPhoto2::Web::WidgetNotFoundError.new("foo")).should be_false
      GPhoto2::Web.report_error?(GPhoto2::Web::BadRequestError.new("Width must be positive")).should be_false
      GPhoto2::Web.report_error?(Kemal::Exceptions::PayloadTooLarge.new).should be_false
    end

    it "returns false for `Kemal::Exceptions::CustomException`" do
      context = HTTP::Server::Context.new(
        HTTP::Request.new("GET", "/"),
        HTTP::Server::Response.new(IO::Memory.new))
      context.response.status = :bad_request

      GPhoto2::Web.report_error?(Kemal::Exceptions::CustomException.new(context)).should be_false
    end

    it "returns false for the client going away mid-response" do
      error = HTTP::Server::ClientError.new("Error while writing data to the client")
      GPhoto2::Web.report_error?(error).should be_false
    end

    it "returns false for errors caused by the camera state" do
      GPhoto2::Web.report_error?(GPhoto2::Web::CameraBusyError.new).should be_false
      GPhoto2::Web.report_error?(GPhoto2::Error.new("Camera busy", LibGPhoto2::GP_ERROR_CAMERA_BUSY)).should be_false
      GPhoto2::Web.report_error?(GPhoto2::Error.new("Not enough space", LibGPhoto2::GP_ERROR_NO_SPACE)).should be_false
    end
  end

  describe ".retry_after" do
    it "returns 1 second for a busy camera" do
      GPhoto2::Web.retry_after(GPhoto2::Web::CameraBusyError.new).should eq 1.second
      GPhoto2::Web.retry_after(GPhoto2::Error.new("Camera busy", LibGPhoto2::GP_ERROR_CAMERA_BUSY))
        .should eq 1.second
    end

    {% for code in %w[GP_ERROR_IO_USB_CLAIM GP_ERROR_IO_LOCK] %}
      it "returns 5 seconds for a gphoto2 error with code `{{ code.id }}`" do
        error = GPhoto2::Error.new("Whatever", LibGPhoto2::{{ code.id }})
        GPhoto2::Web.retry_after(error).should eq 5.seconds
      end
    {% end %}

    it "returns nil for other errors" do
      GPhoto2::Web.retry_after(GPhoto2::Web::CameraNotFoundError.new).should be_nil
      GPhoto2::Web.retry_after(GPhoto2::Error.new("Timeout", LibGPhoto2::GP_ERROR_TIMEOUT)).should be_nil
      GPhoto2::Web.retry_after(Exception.new("Oops")).should be_nil
    end
  end
end
