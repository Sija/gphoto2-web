require "./kemal"

private BROWSER_SAFE_EXTENSIONS = %w[.jpg .jpeg .png .gif .bmp .svg .webp .avif]
private MAGICKLOAD_EXTENSIONS   = %w[.arw .cin .cr2 .cr3 .crw .nef .orf .raf .x3f]

enum ImageOutputFormat
  # largest in size, yet quickest in terms of encoding speed
  JPEG
  # ~half size of JPEG, 3rd to last in terms of encoding speed
  WEBP
  # smallest in size, yet slowest in terms of encoding speed
  AVIF
  # worst quality, 2nd to last in terms of encoding speed
  PNG
  # placeholder type
  AUTO

  # Returns first of *formats* found to be supported by the *request*,
  # `nil` otherwise.
  def self.from_request?(request : HTTP::Request, formats : Enumerable(self)) : self?
    formats.find do |format|
      request_accepts?(request, format.mime_type)
    end
  end

  # :ditto:
  def self.from_request?(request : HTTP::Request, *formats : self) : self?
    from_request?(request, formats)
  end

  # Returns format based on a file extension from the given *path*,
  # `nil` otherwise.
  def self.from_path?(path : Path) : self?
    ext = path.extension.downcase
    each do |format|
      return format if !format.auto? && format.extensions.includes?(ext)
    end
  end

  def extensions
    case self
    in JPEG then {".jpg", ".jpeg"}
    in WEBP then {".webp"}
    in AVIF then {".avif"}
    in PNG  then {".png"}
    in AUTO then raise "Use specific format"
    end
  end

  def extension : String
    extensions.first
  end

  def mime_type : String
    case self
    in JPEG then "image/jpeg"
    in WEBP then "image/webp"
    in AVIF then "image/avif"
    in PNG  then "image/png"
    in AUTO then raise "Use specific format"
    end
  end

  # Returns *image* in a `self` format.
  def to_slice(image : Vips::Image, **options) : Bytes
    case self
    in JPEG then image.jpegsave_buffer(**options)
    in WEBP then image.webpsave_buffer(**options)
    in PNG  then image.pngsave_buffer(**options)
    in AVIF
      Vips::Target.new_to_memory
        .tap do |target|
          image.write_to_target(target, "%.avif", **options)
        end
        .blob
    in AUTO then raise "Use specific format"
    end
  end
end

# Sends the *file*, honoring the `Range` request header, unless *accept_ranges* is `false`
# (i.e. for files that aren't the same between requests, like the captured ones).
def send_file(env, file : GPhoto2::CameraFile, *, mime_type : String? = nil, disposition = nil, accept_ranges : Bool = true)
  restore_headers_on_exception(env.response) do |response|
    if file.preview?
      mime_type ||= "image/jpeg"
    else
      # WARNING: Executes extra calls to underlying camera
      if info = file.info.file?
        if mtime = info.mtime
          response.headers["Last-Modified"] = HTTP.format_time(mtime)
        end
        mime_type ||= info.type
        # Some camera drivers report the size of `0` when it's unknown,
        # which would get the file served empty, so it's not trusted
        size = info.size.try { |value| value unless value.zero? }
      end
    end

    ext = file.path.extension.downcase
    disposition ||= "inline" if ext.in?(BROWSER_SAFE_EXTENSIONS)

    # Files can be streamed (and served in ranges) only when their size
    # is known upfront, since it's promised in the `Content-Length` header
    unless size
      send_file env, file.to_slice,
        mime_type: mime_type,
        filename: file.name,
        disposition: disposition
      return
    end

    range = nil
    if accept_ranges && Kemal.config.max_ranges.positive?
      response.headers["Accept-Ranges"] = "bytes"

      # Overlapping or adjoining ranges are served as a single one, while
      # the other requests for multiple ranges are served the whole file
      # instead, both as allowed by RFC 9110 §14.2
      requested = requested_ranges(env, size).try do |list|
        GPhoto2::Web::ByteRange.coalesce(list)
      end
      if requested && requested.size <= 1
        unless range = requested.first?
          response.status = :range_not_satisfiable
          response.headers["Content-Range"] = "bytes */#{size}"
          # There's no body to describe (`Kemal::InitHandler` sets `text/html`)
          response.headers.delete("Content-Type")
          response.content_length = 0
          return
        end
      end
    else
      response.headers["Accept-Ranges"] = "none"
    end

    stream_file env, file, range,
      size: size,
      mime_type: mime_type,
      disposition: disposition
  end
end

# Returns the satisfiable ranges requested via the `Range` header (an empty array
# if there are none, calling for a `416` response), see `GPhoto2::Web::ByteRange.parse`,
# or `nil` if the header is to be ignored (i.e. it's missing, malformed, or doesn't
# apply to the request), in which case the whole file is to be served.
private def requested_ranges(env, size : UInt64) : Array(GPhoto2::Web::ByteRange)?
  # Ranges are defined for GET requests only (RFC 9110 §14.2)
  return unless env.request.method == "GET"
  return unless header = env.request.headers["Range"]?
  return unless if_range_matches?(env)

  GPhoto2::Web::ByteRange.parse(header, size)
end

# Returns `true` if there's no `If-Range` header, or it matches the `Last-Modified`
# header of the response (RFC 9110 §13.1.5), so that resuming a download of a file
# changed in the meantime doesn't end up corrupted, by getting the whole file instead.
#
# NOTE: Entity tags aren't generated, so only dates can match.
#
# NOTE: RFC 9110 §13.1.5 allows matching dates only when they're strong validators,
# which `Last-Modified` (of one second resolution) isn't, strictly speaking, since a
# file might be changed twice within the same second. Files stored on the camera are
# rarely changed in place though (hence the same trade-off is made by Kemal itself).
private def if_range_matches?(env) : Bool
  return true unless if_range = env.request.headers["If-Range"]?
  return false unless last_modified = env.response.headers["Last-Modified"]?
  return false unless date = HTTP.parse_time(if_range.strip)

  date == HTTP.parse_time(last_modified)
end

# Streams the *file*, being *size* bytes long, or just the given *range* of it
# (with `206 Partial Content`), reading only the requested part from the camera
# (where supported), so that the whole file is never held in memory.
private def stream_file(env, file : GPhoto2::CameraFile, range : GPhoto2::Web::ByteRange?, *, size : UInt64, mime_type : String?, disposition : String?) : Nil
  response = env.response

  if range
    response.status = :partial_content
    response.headers["Content-Range"] = range.content_range(size)
    offset, count = range.first, range.size
  else
    offset, count = 0_u64, size
  end

  response.headers["Content-Disposition"] =
    Kemal::Utils.content_disposition(disposition || "attachment", file.name)

  response.content_type = mime_type || "application/octet-stream"
  response.content_length = count

  # The body of a `HEAD` response is discarded anyway (by `Kemal::HeadRequestHandler`),
  # so there's no point in reading the file from the camera
  return if env.request.method == "HEAD"

  begin
    written = file.write_to(response, offset, count)
    # Writes smaller than the buffer (i.e. the last chunk) are held until
    # flushed, so a client gone by then would be noticed only after the
    # route has finished (i.e. deleting the captured file), unless flushed
    # here. A successful flush only hands the data over to the OS, though.
    response.flush
  rescue ex : HTTP::Server::ClientError
    # The client went away (i.e. a media player seeking elsewhere, which is
    # routine), leaving the response closed, so it's not reported as an error
    # (same as `HTTP::Server` does), while the connection still has to end,
    # since it might outlive the error (i.e. a write timeout), carrying the
    # next response right after the incomplete one (`HTTP::Server` reads the
    # header after the handlers return, even though it's not sent anymore)
    Log.debug(exception: ex.cause) { ex.message }
    response.headers["Connection"] = "close"
    return
  end

  # The file size reported by the camera might be bogus, in which case the
  # promised `Content-Length` can't be met. Raising makes `Kemal::ExceptionHandler`
  # close the connection, so that the client notices the response is incomplete.
  if written < count
    raise IO::EOFError.new \
      "File #{file.path} ended after #{written} of #{count} requested bytes"
  end
end

# ameba:disable Metrics/CyclomaticComplexity
def send_file(env, file : GPhoto2::CameraFile, *, format : ImageOutputFormat?, fallback : ImageOutputFormat = :jpeg, width : Int? = nil, height : Int? = nil, disposition = nil, accept_ranges : Bool = true)
  path = file.path
  path_format = ImageOutputFormat.from_path?(path)

  ext = path.extension.downcase

  if format.nil? || format.auto?
    send_if_same_size = ext.in?(BROWSER_SAFE_EXTENSIONS)
    format = path_format || fallback
  end

  is_same_format = (format == path_format)
  is_same_size = !(width || height)

  if is_same_size && (send_if_same_size || is_same_format)
    send_file env, file,
      disposition: disposition,
      accept_ranges: accept_ranges
    return
  end

  if ext.in?(MAGICKLOAD_EXTENSIONS)
    image, _ = Vips::Image.magickload_buffer(file.to_slice)
  else
    image = Vips::Image.new_from_buffer(file.to_slice)
  end

  unless is_same_size
    image = image.thumbnail_image(
      width: width || image.width,
      height: height,
      size: Vips::Enums::Size::Down,
    )
  end

  restore_headers_on_exception(env.response) do |response|
    # WARNING: Executes extra calls to underlying camera
    if info = file.info.file?
      if mtime = info.mtime
        response.headers["Last-Modified"] = HTTP.format_time(mtime)
      end
    end

    filename = String.build do |str|
      str << path.stem
      str << "-w#{width}" if width
      str << "-h#{height}" if height
      str <<
        case
        when is_same_format
          # original extension unchanged (jpeg)
          path.extension
        when path.extension.chars.select!(&.letter?).all?(&.uppercase?)
          # new extension keeping original uppercase (JPG)
          format.extension.upcase
        else
          # new extension (jpg)
          format.extension
        end
    end
    disposition ||= "inline"

    send_file env, format.to_slice(image),
      mime_type: format.mime_type,
      filename: filename,
      disposition: disposition
  end
end

def send_folder_zip(env, folder : GPhoto2::CameraFolder, archive_name : String? = nil) : Nil
  archive_name ||= folder.name

  restore_headers_on_exception(env.response) do
    folder.to_zip_file(archive_name) do |file|
      send_file env, file.path,
        mime_type: "application/zip",
        filename: "#{archive_name}.zip"
    end
  end
end
