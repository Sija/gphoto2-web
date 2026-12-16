module GPhoto2::Web
  class CameraWrapper
    # Raised by `#with_camera` if the camera has been closed (see `.close`)
    # while waiting for it, meaning the wrapper is to be replaced with
    # a new one.
    #
    # NOTE: Inherits from `::Exception`, since `Exception` would resolve
    # to `GPhoto2::Exception` here, meant for the errors raised by the shard.
    class ClosedError < ::Exception
      def initialize
        super("Camera has been closed")
      end
    end

    # Closes the cameras of all *wrappers*, yielding once they're closed,
    # yet before they're released to the requests waiting for them (see
    # `#with_camera`), so that the closed wrappers can be replaced with
    # the new ones meanwhile.
    #
    # Waits for each one of the cameras to be not in use anymore first,
    # and raises `CameraBusyError` if any of them isn't released in time,
    # leaving all of them open (and not yielding).
    #
    # NOTE: The cameras are waited for one by one, while holding the ones
    # waited for already, so the requests for these wait as well (up to
    # their timeout), until all of the cameras are closed.
    def self.close(wrappers : Enumerable(self), &) : Nil
      acquired = [] of {self, Camera}
      begin
        wrappers.each do |wrapper|
          acquired << {wrapper, wrapper.checkout}
        end

        # Unless closed by another call meanwhile, while all of the acquired
        # ones still need to be handed back (see below)
        to_close = acquired.reject &.first.closed?

        # All of them are marked as closed first, so that none is used
        # anymore, even if closing any of them fails
        to_close.each &.first.mark_closed

        begin
          close_cameras(to_close.map(&.last))
        ensure
          # The wrappers marked as closed must be replaced in any case
          yield
        end
      ensure
        acquired.each do |wrapper, camera|
          wrapper.checkin(camera)
        end
      end
    end

    # Closes all of the *cameras*, even if closing any of them fails,
    # raising the first error afterwards.
    private def self.close_cameras(cameras : Enumerable(Camera)) : Nil
      error = nil
      cameras.each do |camera|
        camera.close
      rescue ex
        error ||= ex
      end
      raise error if error
    end

    getter camera : Camera

    # Whether the camera has been closed (see `.close`), in which case
    # the wrapper is no longer to be used, but replaced with a new one.
    getter? closed = false

    def initialize(@camera, @timeout : Time::Span = Web.camera_timeout)
      # Holds the camera while it's not used by any request
      @available = Channel(Camera).new(1)
      @available.send(@camera)
    end

    # Yields the camera, once it's not used by any other request anymore,
    # waiting for it up to the timeout given upon initialization.
    #
    # Raises `CameraBusyError` if the timeout is reached, or `ClosedError`
    # if the camera has been closed (see `.close`) while waiting for it,
    # since using it would reopen it.
    def with_camera(&)
      camera = checkout
      begin
        raise ClosedError.new if closed?
        yield camera
      ensure
        checkin(camera)
      end
    end

    protected def checkout : Camera
      select
      when camera = @available.receive
        camera
      when timeout(@timeout)
        raise CameraBusyError.new
      end
    end

    protected def checkin(camera : Camera) : Nil
      @available.send(camera)
    end

    protected def mark_closed : Nil
      @closed = true
    end

    forward_missing_to @camera
  end
end
