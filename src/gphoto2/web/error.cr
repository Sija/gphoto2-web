module GPhoto2::Web
  class CameraNotFoundError < Exception
    def initialize
      super("Camera not found")
    end
  end

  class CameraBusyError < Exception
    def initialize
      super("Camera is busy")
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
