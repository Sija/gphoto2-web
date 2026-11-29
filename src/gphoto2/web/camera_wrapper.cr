module GPhoto2::Web
  class CameraWrapper
    getter camera : Camera

    def initialize(@camera, @timeout : Time::Span = Web.camera_timeout)
      # Holds the camera while it's not used by any request
      @available = Channel(Camera).new(1)
      @available.send(@camera)
    end

    # Yields the camera, once it's not used by any other request anymore,
    # waiting for it up to the timeout given upon initialization.
    #
    # Raises `CameraBusyError` if the timeout is reached.
    def with_camera(&)
      camera =
        select
        when available = @available.receive
          available
        when timeout(@timeout)
          raise CameraBusyError.new
        end

      begin
        yield camera
      ensure
        @available.send(camera)
      end
    end

    forward_missing_to @camera
  end
end
