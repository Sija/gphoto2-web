require "./web/*"

module GPhoto2::Web
  @@cameras : Array(CameraWrapper)?
  @@cameras_mutex : Mutex = Mutex.new

  # How long the requests wait for a camera used by another request,
  # before giving up with `CameraBusyError`.
  #
  # NOTE: Applies to the cameras detected afterwards (see `.reset_cameras`).
  class_property camera_timeout : Time::Span = 10.seconds

  # Returns the cameras, detecting them on first call (or after `.reset_cameras`).
  #
  # NOTE: The returned array is never modified, but replaced by `.reset_cameras`,
  # so it's safe to use after the mutex is unlocked.
  def self.cameras : Array(CameraWrapper)
    @@cameras_mutex.synchronize do
      @@cameras ||=
        Camera.all.map &->CameraWrapper.new(Camera)
    end
  end

  # Closes the cameras, so that they're detected anew on the next call to `.cameras`.
  #
  # Waits for the cameras to be not in use anymore first, without locking the list,
  # so that the requests for the other cameras aren't blocked meanwhile.
  #
  # Raises `CameraBusyError` if any of them isn't released in time.
  #
  # NOTE: See `CameraWrapper.close` for the caveats.
  def self.reset_cameras : Nil
    return unless cameras = @@cameras_mutex.synchronize { @@cameras }

    CameraWrapper.close(cameras) do
      @@cameras_mutex.synchronize do
        # Unless reset by another call meanwhile
        @@cameras = nil if @@cameras.same?(cameras)
      end
    end
  end

  def self.camera_by_id(id, *, exit = false, &)
    Debug.log id

    # The list of cameras isn't locked while the camera is in use, so that
    # the requests using it (i.e. streaming a file to a slow client) don't
    # block the requests for the other cameras, or for the list itself.
    previous = nil
    loop do
      wrapper = cameras.find &.camera.id.to_s.==(id)
      wrapper || raise CameraNotFoundError.new

      # Can't happen, as the closed wrappers are always replaced right away
      # (see `.reset_cameras`), but better safe than looping forever
      if wrapper.same?(previous)
        raise "Camera #{id} has been closed, yet not replaced"
      end
      previous = wrapper

      begin
        result = wrapper.with_camera do |camera|
          yield camera
        ensure
          camera.exit if exit
        end
        return result
      rescue CameraWrapper::ClosedError
        # The camera has been closed while waiting for it (see `.reset_cameras`),
        # so it's looked up once again, among the newly detected cameras
      end
    end
  end

  # Returns the JSON params of the request body (`env.params.json`).
  #
  # Raises `UnsupportedMediaTypeError` unless the body is JSON (see `request_json?`),
  # or `BadRequestError` unless it's a non-empty JSON object.
  def self.json_body!(env : HTTP::Server::Context)
    request_json?(env.request) ||
      raise UnsupportedMediaTypeError.new("Request body must be JSON")

    json = env.params.json
    # Kemal ignores the JSON bodies other than an object or an array,
    # putting the latter under the `_json` key, rather than the params
    if json.empty? || json["_json"]?.is_a?(Array)
      raise BadRequestError.new("Request body must be a non-empty JSON object")
    end
    json
  end

  # Returns the config widget of the given *camera* by its *name*.
  #
  # Raises `WidgetNotFoundError` if it doesn't exist.
  def self.widget!(camera : Camera, name : String) : CameraWidget::Base
    camera.config[name]? || raise WidgetNotFoundError.new(name)
  end

  # Returns the config widget of the given *camera* by its *name*, to be updated.
  #
  # Raises `WidgetNotFoundError` if it doesn't exist, `WidgetValuelessError`
  # if it has no value, or `WidgetReadOnlyError` if it's read-only.
  def self.writable_widget!(camera : Camera, name : String) : CameraWidget::Base
    widget = widget!(camera, name)
    case widget
    when CameraWidget::Window, CameraWidget::Section, CameraWidget::Button
      # Setting their value raises `GPhoto2::NotImplementedError`
      raise WidgetValuelessError.new(name)
    end
    raise WidgetReadOnlyError.new(name) if widget.readonly?
    widget
  end
end
