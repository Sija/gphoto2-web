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
end
