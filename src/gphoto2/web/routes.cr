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
    delete = GPhoto2::Web::DeleteMode.from_param?(value) || raise ArgumentError.new \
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
    camera.update(env.params.json)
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
  value = env.params.json["value"]

  GPhoto2::Web.camera_by_id(id) do |camera|
    camera.config.has_key?(widget) ||
      raise GPhoto2::Web::WidgetNotFoundError.new(widget)

    camera.update({widget => value})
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
    folder = camera
      .filesystem(path.dirname)
      .mkdir(path.basename)

    send_json env, folder
  end
end

# /cameras/:id/blob

get "/cameras/:id/blob/*filepath" do |env|
  id = env.params.url["id"]
  filepath = env.params.url["filepath"]

  query_params = env.params.query

  if format = query_params["format"]?.presence
    format = ImageOutputFormat.parse?(format) || raise ArgumentError.new \
      "Format must be one of: #{ImageOutputFormat.values.join(", ", &.to_s.underscore)}"
  end

  if width = query_params["width"]?.presence
    width = width.to_i? || raise ArgumentError.new("Width must be an integer")
    width.positive? || raise ArgumentError.new("Width must be positive")
  end
  if height = query_params["height"]?.presence
    height = height.to_i? || raise ArgumentError.new("Height must be an integer")
    height.positive? || raise ArgumentError.new("Height must be positive")
  end

  download = query_params["download"]? == "true"
  disposition = "attachment" if download

  GPhoto2::Web.camera_by_id(id) do |camera|
    file = camera.blob(filepath)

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
    camera
      .blob(filepath)
      .delete
  end
  send_204 env
end

put "/cameras/:id/blob/*filepath" do |env|
  id = env.params.url["id"]
  filepath = env.params.url["filepath"]
  filepath = Path.posix("/", filepath)

  upload =
    env.params.files["file"]? ||
      raise ArgumentError.new("Missing file")

  mime_type =
    upload.headers["Content-Type"]? ||
      MIME.from_filename?(upload.filename || filepath.basename)

  GPhoto2::Web.camera_by_id(id) do |camera|
    data = upload.tempfile.getb_to_end

    file = camera
      .filesystem(filepath.dirname)
      .put(filepath.basename, data,
        mime_type: mime_type,
        mtime: upload.modification_time,
      )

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

error 404 do |env|
  Kemal::Utils.append_vary(env.response.headers, "Accept")

  if request_accepts_json?(env.request)
    send_json env, GPhoto2::Web.error_payload("Not found")
  else
    render_404
  end
end

# Errors responded to by Kemal itself, i.e. an unparseable request body,
# an unsupported request method or a request payload being too large
{% for status in %i[bad_request method_not_allowed payload_too_large] %}
  error :{{ status.id }} do |env, err|
    Kemal::Utils.append_vary(env.response.headers, "Accept")

    if request_accepts_json?(env.request)
      send_json env, GPhoto2::Web.error_payload(err, env.response.status)
    else
      env.response.content_type = "text/plain"
      GPhoto2::Web.error_message(err, env.response.status)
    end
  end
{% end %}

error 500 do |env, err|
  status = GPhoto2::Web.error_status(err)

  env.response.status = status
  env.response.headers["Retry-After"] = "1" if status.service_unavailable?

  Kemal::Utils.append_vary(env.response.headers, "Accept")

  if request_accepts_json?(env.request)
    send_json env, GPhoto2::Web.error_payload(err, status)
  else
    send_html env, Kemal::ExceptionPage.new(env, err)
  end
end
