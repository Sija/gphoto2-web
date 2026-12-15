module GPhoto2::Web
  # Base class of the errors raised by the routes, responded to with `#status`.
  #
  # NOTE: Inherits from `::Exception`, since `Exception` would resolve
  # to `GPhoto2::Exception` here, meant for the errors raised by the shard.
  abstract class HTTPError < ::Exception
    # Returns the HTTP status to respond with.
    abstract def status : HTTP::Status

    # Defines `#status`, returning the given *status* (i.e. `http_status :not_found`).
    private macro http_status(status)
      def status : HTTP::Status
        HTTP::Status::{{ status.id.upcase }}
      end
    end

    # Returns how long the client should wait before retrying the request,
    # if it's worth retrying at all (see `GPhoto2::Web.retry_after`).
    def retry_after : Time::Span?
    end
  end

  class CameraNotFoundError < HTTPError
    def initialize
      super("Camera not found")
    end

    http_status :not_found
  end

  class WidgetNotFoundError < HTTPError
    def initialize(name : String)
      super("Widget not found: #{name}")
    end

    http_status :not_found
  end

  # Raised for an attempt to update a read-only widget.
  class WidgetReadOnlyError < HTTPError
    def initialize(name : String)
      super("Widget is read-only: #{name}")
    end

    http_status :conflict
  end

  # Raised for an attempt to update a widget without a value
  # (i.e. `CameraWidget::Button`).
  class WidgetValuelessError < HTTPError
    def initialize(name : String)
      super("Widget has no value: #{name}")
    end

    http_status :conflict
  end

  # Raised for a request body of an unsupported media type.
  class UnsupportedMediaTypeError < HTTPError
    http_status :unsupported_media_type
  end

  # Raised for invalid or missing request parameters.
  class BadRequestError < HTTPError
    http_status :bad_request
  end

  class CameraBusyError < HTTPError
    def initialize
      super("Camera is busy")
    end

    http_status :service_unavailable

    # The camera gets released as soon as the request using it is done.
    def retry_after : Time::Span?
      1.second
    end
  end

  # Yields, re-raising the `ArgumentError` raised within the block
  # as `BadRequestError`, keeping the original error as its cause.
  #
  # Meant to wrap the calls validating the values given by the client
  # (i.e. setting values, file names), so these are responded to with
  # `400 Bad Request`, while the ones raised elsewhere (i.e. by a bug)
  # are still responded to with `500 Internal Server Error`.
  #
  # NOTE: The block should be kept as narrow as possible, since the errors
  # raised by a bug within it are responded to with `400 Bad Request` too.
  # Some of the calls (i.e. `Camera#update`, `CameraFolder#put`) validate
  # the values and perform the camera I/O at once, so these can't be told
  # apart there.
  def self.as_bad_request(&)
    yield
  rescue ex : ArgumentError
    raise BadRequestError.new(ex.message, ex)
  end

  # Returns the HTTP status to respond with for the given *error*.
  def self.error_status(error : ::Exception) : HTTP::Status
    case error
    when HTTPError
      error.status
    when Kemal::Exceptions::RouteNotFound
      HTTP::Status::NOT_FOUND
    when Kemal::Exceptions::BadRequest,
         Kemal::Exceptions::InvalidQueryRequest
      HTTP::Status::BAD_REQUEST
    when Kemal::Exceptions::MethodNotAllowed
      HTTP::Status::METHOD_NOT_ALLOWED
    when Kemal::Exceptions::PayloadTooLarge
      HTTP::Status::PAYLOAD_TOO_LARGE
    when GPhoto2::Error
      error_status(error.code)
    else
      HTTP::Status::INTERNAL_SERVER_ERROR
    end
  end

  # Returns whether the given *error* should be reported (i.e. to Sentry),
  # which is the case for the unexpected ones only, responded to with
  # `500 Internal Server Error` (see `.error_status`), as well as for
  # the messages (allowing its use as `Raven::Configuration#should_capture`).
  def self.report_error?(error : ::Exception | String) : Bool
    case error
    when String
      true
    when Kemal::Exceptions::CustomException
      # Raised by Kemal for a route responding with a status having an error
      # handler, rather than an actual error (and carrying no status itself)
      false
    when HTTP::Server::ClientError
      # The client went away mid-response (i.e. aborting a download),
      # which is routine (same as `HTTP::Server` treats it)
      false
    else
      error_status(error).internal_server_error?
    end
  end

  # Returns how long the client should wait before retrying the request
  # failed with the given *error*, if it's worth retrying at all
  # (sent as the `Retry-After` header).
  def self.retry_after(error : ::Exception) : Time::Span?
    case error
    when HTTPError
      error.retry_after
    when GPhoto2::Error
      case error.code
      when LibGPhoto2::GP_ERROR_CAMERA_BUSY
        1.second
      when LibGPhoto2::GP_ERROR_IO_USB_CLAIM,
           LibGPhoto2::GP_ERROR_IO_LOCK
        # Claimed by another process, which takes a while to release it, if ever
        5.seconds
      end
    end
  end

  # Returns the HTTP status to respond with for the given libgphoto2 error *code*.
  def self.error_status(code : Int32) : HTTP::Status
    case code
    when LibGPhoto2::GP_ERROR_CAMERA_BUSY,
         LibGPhoto2::GP_ERROR_IO_USB_CLAIM,
         LibGPhoto2::GP_ERROR_IO_LOCK
      # The latter two are reported for a camera claimed by another
      # process (i.e. `PTPCamera` on macOS), possibly released later on
      HTTP::Status::SERVICE_UNAVAILABLE
    when LibGPhoto2::GP_ERROR_TIMEOUT
      HTTP::Status::GATEWAY_TIMEOUT
    when LibGPhoto2::GP_ERROR_DIRECTORY_NOT_FOUND,
         LibGPhoto2::GP_ERROR_FILE_NOT_FOUND
      HTTP::Status::NOT_FOUND
    when LibGPhoto2::GP_ERROR_DIRECTORY_EXISTS,
         LibGPhoto2::GP_ERROR_FILE_EXISTS
      HTTP::Status::CONFLICT
    when LibGPhoto2::GP_ERROR_NOT_SUPPORTED
      HTTP::Status::NOT_IMPLEMENTED
    when LibGPhoto2::GP_ERROR_NO_SPACE
      HTTP::Status::INSUFFICIENT_STORAGE
    else
      HTTP::Status::INTERNAL_SERVER_ERROR
    end
  end

  # Returns the message of the given *error*, falling back to
  # the description of the response *status* if it's blank.
  def self.error_message(error : ::Exception, status : HTTP::Status = error_status(error)) : String
    error.message.presence || status.description || status.to_s
  end

  # Returns the JSON-serializable error payload for the given *error*:
  # `{error: {message: String, code: Int32}}` for `GPhoto2::Error`
  # (carrying the libgphoto2 error code), and `{error: {message: String}}`
  # otherwise (see `.error_message` for the message used).
  def self.error_payload(error : ::Exception, status : HTTP::Status = error_status(error))
    message = error_message(error, status)

    case error
    when GPhoto2::Error
      error_payload(message, error.code)
    else
      error_payload(message)
    end
  end

  # :ditto:
  def self.error_payload(message : String, code : Int32)
    {error: {message: message, code: code}}
  end

  # :ditto:
  def self.error_payload(message : String)
    {error: {message: message}}
  end
end
