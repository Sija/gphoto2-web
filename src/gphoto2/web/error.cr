module GPhoto2::Web
  class CameraNotFoundError < Exception
    def initialize
      super("Camera not found")
    end
  end

  class WidgetNotFoundError < Exception
    def initialize(name : String)
      super("Widget not found: #{name}")
    end
  end

  class CameraBusyError < Exception
    def initialize
      super("Camera is busy")
    end
  end

  # Returns the HTTP status to respond with for the given *error*.
  def self.error_status(error : ::Exception) : HTTP::Status
    case error
    when CameraBusyError
      HTTP::Status::SERVICE_UNAVAILABLE
    when CameraNotFoundError, WidgetNotFoundError
      HTTP::Status::NOT_FOUND
    when ArgumentError, KeyError
      # Raised for invalid or missing request parameters
      # (i.e. setting values, query params, JSON body keys)
      HTTP::Status::BAD_REQUEST
    when GPhoto2::Error
      error_status(error.code)
    else
      HTTP::Status::INTERNAL_SERVER_ERROR
    end
  end

  # Returns the HTTP status to respond with for the given libgphoto2 error *code*.
  def self.error_status(code : Int32) : HTTP::Status
    case code
    when LibGPhoto2::GP_ERROR_CAMERA_BUSY
      HTTP::Status::SERVICE_UNAVAILABLE
    when LibGPhoto2::GP_ERROR_BAD_PARAMETERS,
         LibGPhoto2::GP_ERROR_PATH_NOT_ABSOLUTE
      HTTP::Status::BAD_REQUEST
    when LibGPhoto2::GP_ERROR_MODEL_NOT_FOUND,
         LibGPhoto2::GP_ERROR_DIRECTORY_NOT_FOUND,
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

  # Returns the JSON-serializable error payload for the given *error*:
  # `{error: {message: String, code: Int32}}` for `GPhoto2::Error`
  # (carrying the libgphoto2 error code), and `{error: {message: String}}`
  # otherwise.
  def self.error_payload(error : ::Exception)
    case error
    when GPhoto2::Error
      error_payload(error.message.to_s, error.code)
    else
      error_payload(error.message.to_s)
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
