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

  def self.reset_cameras : Nil
    return unless @@cameras

    @@cameras_mutex.synchronize do
      @@cameras.try &.each &.with_camera &.close
      @@cameras = nil
    end
  end

  def self.camera_by_id(id, *, exit = false, &)
    Debug.log id

    # The list of cameras isn't locked while the camera is in use, so that
    # the requests using it (i.e. streaming a file to a slow client) don't
    # block the requests for the other cameras, or for the list itself.
    wrapper = cameras.find &.camera.id.to_s.==(id)
    wrapper || raise CameraNotFoundError.new

    wrapper.with_camera do |camera|
      yield camera
    ensure
      camera.exit if exit
    end
  end
end
