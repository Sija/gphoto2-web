# /cameras

get "/cameras" do |env|
  reload = env.params.query["reload"]? == "true"

  GPhoto2::Web.reset_cameras if reload
  send_json env, GPhoto2::Web.cameras
end

# /cameras/:id

get "/cameras/:id" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_json env, camera
  end
end

get "/cameras/:id/capture" do |env|
  id = env.params.url["id"]
  delete = GPhoto2::Web::DeleteMode::Never

  if value = env.params.query["delete"]?.presence
    delete = GPhoto2::Web::DeleteMode.from_param?(value) || raise GPhoto2::Web::BadRequestError.new \
      "Delete must be one of: #{GPhoto2::Web::DeleteMode.values.join(", ", &.to_s.underscore)}"
  end

  GPhoto2::Web.camera_by_id(id) do |camera|
    file = camera.capture
    success = false
    begin
      # Every request captures a new file, so serving a range of it
      # (i.e. to resume a download) would mix up different files
      send_file env, file, format: :auto, accept_ranges: false
      # The response is closed already only if the client went away mid-download
      success = !env.response.closed?
    ensure
      file.delete if delete.delete?(success: success)
    end
  end
end

get "/cameras/:id/preview" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_file env, camera.preview
  end
end

get "/cameras/:id/exit" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    camera.exit
  end
  send_204 env
end

# /cameras/:id/storage

get "/cameras/:id/storage" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_json env, camera.storage_info
  end
end

# /cameras/:id/config

get "/cameras/:id/config" do |env|
  id = env.params.url["id"]
  reload = env.params.query["reload"]? == "true"
  flat = env.params.query["flat"]? == "true"

  GPhoto2::Web.camera_by_id(id) do |camera|
    camera.reload if reload
    send_json env, flat ? camera.config : camera.window
  end
end

patch "/cameras/:id/config" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    request_json?(env.request) ||
      raise GPhoto2::Web::UnsupportedMediaTypeError.new("Request body must be JSON")

    values = env.params.json
    values.each_key do |key|
      GPhoto2::Web.writable_widget!(camera, key)
    rescue ex : GPhoto2::Web::WidgetNotFoundError
      # Unknown widgets given in the body make the request invalid,
      # rather than the resource missing
      raise GPhoto2::Web::BadRequestError.new(ex.message, ex)
    end

    # Validates the values (raising `ArgumentError`)
    # and saves them, see `GPhoto2::Web.as_bad_request`
    GPhoto2::Web.as_bad_request do
      camera.update(values)
    end
  end
  send_204 env
end

# /cameras/:id/config/:widget

get "/cameras/:id/config/:widget" do |env|
  id = env.params.url["id"]
  widget = env.params.url["widget"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    config = camera.config[widget]? ||
             raise GPhoto2::Web::WidgetNotFoundError.new(widget)

    send_json env, config
  end
end

patch "/cameras/:id/config/:widget" do |env|
  id = env.params.url["id"]
  widget = env.params.url["widget"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    GPhoto2::Web.writable_widget!(camera, widget)

    request_json?(env.request) ||
      raise GPhoto2::Web::UnsupportedMediaTypeError.new("Request body must be JSON")

    json = env.params.json
    json.has_key?("value") ||
      raise GPhoto2::Web::BadRequestError.new("Missing value")
    value = json["value"]

    # Validates the values (raising `ArgumentError`)
    # and saves them, see `GPhoto2::Web.as_bad_request`
    GPhoto2::Web.as_bad_request do
      camera.update({widget => value})
    end
  end
  send_204 env
end

# /cameras/:id/fs

get "/cameras/:id/fs" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_json env, camera.filesystem
  end
end

get "/cameras/:id/fs/*path" do |env|
  id = env.params.url["id"]
  path = env.params.url["path"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_json env, camera / path
  end
end

delete "/cameras/:id/fs/*path" do |env|
  id = env.params.url["id"]
  path = env.params.url["path"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    camera
      .filesystem(path)
      .delete
  end
  send_204 env
end

put "/cameras/:id/fs/*path" do |env|
  id = env.params.url["id"]
  path = env.params.url["path"]
  path = Path.posix("/", path)

  GPhoto2::Web.camera_by_id(id) do |camera|
    parent = camera.filesystem(path.dirname)
    folder = GPhoto2::Web.as_bad_request do
      parent.mkdir(path.basename)
    end

    send_json env, folder
  end
end

# /cameras/:id/blob

get "/cameras/:id/blob/*filepath" do |env|
  id = env.params.url["id"]
  filepath = env.params.url["filepath"]

  query_params = env.params.query

  if format = query_params["format"]?.presence
    format = ImageOutputFormat.parse?(format) || raise GPhoto2::Web::BadRequestError.new \
      "Format must be one of: #{ImageOutputFormat.values.join(", ", &.to_s.underscore)}"
  end

  if width = query_params["width"]?.presence
    width = width.to_i? || raise GPhoto2::Web::BadRequestError.new("Width must be an integer")
    width.positive? || raise GPhoto2::Web::BadRequestError.new("Width must be positive")
  end
  if height = query_params["height"]?.presence
    height = height.to_i? || raise GPhoto2::Web::BadRequestError.new("Height must be an integer")
    height.positive? || raise GPhoto2::Web::BadRequestError.new("Height must be positive")
  end

  download = query_params["download"]? == "true"
  disposition = "attachment" if download

  GPhoto2::Web.camera_by_id(id) do |camera|
    file = GPhoto2::Web.as_bad_request do
      camera.blob(filepath)
    end

    Kemal::Utils.append_vary(env.response.headers, "Accept")

    if request_accepts_json?(env.request)
      send_json env, file
    else
      if format || width || height
        send_file env, file,
          format: format,
          width: width,
          height: height,
          disposition: disposition
      else
        send_file env, file,
          disposition: disposition
      end
    end
  end
end

delete "/cameras/:id/blob/*filepath" do |env|
  id = env.params.url["id"]
  filepath = env.params.url["filepath"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    file = GPhoto2::Web.as_bad_request do
      camera.blob(filepath)
    end
    file.delete
  end
  send_204 env
end

put "/cameras/:id/blob/*filepath" do |env|
  id = env.params.url["id"]
  filepath = env.params.url["filepath"]
  filepath = Path.posix("/", filepath)

  upload =
    env.params.files["file"]? ||
      raise GPhoto2::Web::BadRequestError.new("Missing file")

  mime_type =
    upload.headers["Content-Type"]? ||
      MIME.from_filename?(upload.filename || filepath.basename)

  GPhoto2::Web.camera_by_id(id) do |camera|
    data = upload.tempfile.getb_to_end

    folder = camera.filesystem(filepath.dirname)
    # Validates the file name and MIME type (raising `ArgumentError`)
    # and uploads the file, see `GPhoto2::Web.as_bad_request`
    file = GPhoto2::Web.as_bad_request do
      folder.put(filepath.basename, data,
        mime_type: mime_type,
        mtime: upload.modification_time,
      )
    end

    Kemal::Utils.append_vary(env.response.headers, "Accept")

    if request_accepts_json?(env.request)
      send_json env, file
    else
      send_204 env
    end
  end
end

# /cameras/:id/zip

get "/cameras/:id/zip" do |env|
  id = env.params.url["id"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_folder_zip env, camera.filesystem,
      archive_name: camera.model
  end
end

get "/cameras/:id/zip/*path" do |env|
  id = env.params.url["id"]
  path = env.params.url["path"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    send_folder_zip env, camera / path
  end
end

# Error pages

# Responds with the given *error* and *status*: with the JSON error object
# to the requests accepting `application/json` (see `GPhoto2::Web.error_payload`),
# otherwise with the exception page.
def send_error(env, error : Exception, status : HTTP::Status = env.response.status) : Nil
  env.response.status = status
  if retry_after = GPhoto2::Web.retry_after(error)
    env.response.headers["Retry-After"] = retry_after.total_seconds.ceil.to_i.to_s
  end

  Kemal::Utils.append_vary(env.response.headers, "Accept")

  if request_accepts_json?(env.request)
    send_json env, GPhoto2::Web.error_payload(error, status)
  else
    send_html env, Kemal::ExceptionPage.new(env, error)
  end
end

# Errors responded to by Kemal itself, i.e. a route not found,
# an unparseable request body, an unsupported request method
# or a request payload being too large
{% for status in %i[not_found bad_request method_not_allowed payload_too_large] %}
  error :{{ status.id }} do |env, err|
    send_error env, err
  end
{% end %}

error 500 do |env, err|
  send_error env, err, GPhoto2::Web.error_status(err)
end
