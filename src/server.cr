require "./gphoto2-web"

Log.setup do |config|
  config.bind "raven.*", :warn, Log::IOBackend.new
  config.bind "*", :debug, Raven::LogBackend.new(record_breadcrumbs: true)
  config.bind "*", :warn, Raven::LogBackend.new(capture_exceptions: true)
  config.bind "*", :fatal, Raven::LogBackend.new(capture_all: true)
end

if timeout = ENV["CAMERA_TIMEOUT"]?.presence
  seconds = timeout.to_f?
  unless seconds && seconds.positive? && seconds.finite?
    abort "CAMERA_TIMEOUT must be a positive number of seconds, got: #{timeout.inspect}"
  end
  GPhoto2::Web.camera_timeout = seconds.seconds
end

Raven.configure do |config|
  config.async = true
  config.current_environment = Kemal.config.env
  # Errors caused by the client, or the camera state (i.e. a busy camera),
  # aren't reported, since they're expected to happen
  config.should_capture = ->(message_or_ex : Exception | String) {
    !message_or_ex.is_a?(Exception) || GPhoto2::Web.report_error?(message_or_ex)
  }
end

Kemal.config do |config|
  config.powered_by_header = false
  config.max_request_body_size = 64 * 1024 * 1024 # 64MB
  config.logger = Raven::Kemal::LogHandler.new(Kemal::LogHandler.new)
  config.add_handler Raven::Kemal::ExceptionHandler.new

  if origins = ENV["CORS_ORIGINS"]?.presence
    begin
      config.add_handler GPhoto2::Web::CORSHandler.parse(origins)
    rescue ex : ArgumentError
      abort "CORS_ORIGINS must be a comma-separated list of origins (or `*`): #{ex.message}"
    end
  end
end

Kemal.run
