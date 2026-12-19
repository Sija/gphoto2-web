# gphoto2-web [![CI](https://github.com/Sija/gphoto2-web/actions/workflows/ci.yml/badge.svg)](https://github.com/Sija/gphoto2-web/actions/workflows/ci.yml) [![License](https://img.shields.io/github/license/Sija/gphoto2-web.svg)](https://github.com/Sija/gphoto2-web/blob/master/LICENSE)

REST web API for the [libgphoto2](http://www.gphoto.org) library. You can use it to take pictures, previews (handy for implementing poor man's liveview feature), control/obtain various camera settings, and access connected camera's filesystem - all via JSON-based requests.

## Goals

- Providing a generic camera REST API
- Providing a feature parity with [libgphoto2](https://github.com/gphoto/libgphoto2) library
- Being a testbed for [gphoto2.cr](https://github.com/Sija/gphoto2.cr) shard
- Clean and readable code ✨
- Rock-solid stability 🪨
- High performance 🚀

## Non-Goals

- Including customizable business logic
- Including camera-specific features

## Features

### 🐻 Necessities

- Multiple cameras support
- Camera detection
- Camera identification
- Camera connection reloading
- Camera ability detection
- Image capture [^1]
- Live-view [^1]
- Configuration reading/modification [^1]
- Filesystem access [^1]

### 🦊 Creature Comforts

- Folder download as ZIP archive [^1]
- Folder creation [^1]
- Folder removal [^1]
- File download (in several formats [^2]) [^1]
- Partial file download (via `Range` header) [^1]
- File preview (incl. _raw_ camera formats) [^1]
- File upload [^1]
- File removal [^1]
- CORS support (opt-in)

[^1]: Works only with supported cameras
[^2]: JPEG, WEBP, AVIF, PNG

## Setup

> [!TIP]
> Passing `SENTRY_DSN` env var while building/running will provide you with error reporting

- Run `shards install` in order to install required dependencies
- Next, execute `shards build [--release] [-Dpreview_mt]` to build the binary
- Now you're ready to go!
  - It's as easy as running `./bin/server` in your terminal
  - Checking the http://localhost:3000/cameras endpoint will give you a list of detected cameras

### Configuration

The server can be configured with the following env variables (see [`.env.example`](.env.example)):

| Name             | Default | Description                                                                                                              |
| ---------------- | ------- | ------------------------------------------------------------------------------------------------------------------------ |
| `CAMERA_TIMEOUT` | `10`    | Number of seconds a request waits for the camera used by another request (i.e. a download), before responding with `503` |
| `CORS_ORIGINS`   |         | Comma-separated list of origins allowed to make cross-origin requests (i.e. `http://localhost:5173`), or `*` for any     |

## Usage

### Available endpoints

#### `/health`

- `GET /health`

    Example response:

    ```json
    {
      "status": "online"
    }
    ```

#### `/exit`

- `HEAD /exit`

    Gracefully shuts down the server: requests already being served have up to 30 seconds to finish, after which they are interrupted.

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

#### `/cameras`

- `GET /cameras`

    Parameters:

    | name     | value  | description                        |
    | -------- | ------ | ---------------------------------- |
    | `reload` | `true` | Reloads the camera list beforehand |

    Example response:

    ```json
    [
      {
        "id": "5a337150-30ba-40fd-adc2-b9ffacdad188",
        "model": "Nikon DSC D3200",
        "port": "usb:001,005",
        "abilities": {
          "driver_status": "production",
          "device_type": "still_camera",
          "operations": [
            "capture_image",
            "capture_preview",
            "config",
            "trigger_capture"
          ],
          "file_operations": [
            "delete",
            "preview"
          ],
          "folder_operations": [
            "make_dir",
            "remove_dir"
          ]
        }
      }
    ]
    ```

#### `/cameras/:id`

- `GET /cameras/:id`

    Example response:

    ```json
    {
      "id": "5a337150-30ba-40fd-adc2-b9ffacdad188",
      "model": "Nikon DSC D3200",
      "port": "usb:001,005",
      "abilities": {
        "driver_status": "production",
        "device_type": "still_camera",
        "operations": [
          "capture_image",
          "capture_preview",
          "config",
          "trigger_capture"
        ],
        "file_operations": [
          "delete",
          "preview"
        ],
        "folder_operations": [
          "make_dir",
          "remove_dir"
        ]
      }
    }
    ```

- `GET /cameras/:id/capture`

    Parameters:

    | name     | value                                | description                                                                                                                                                                     |
    | -------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
    | `delete` | `never`<br>`on_success`<br>`always` | Deletes the image after capture: never (default), only when it's been sent in full, or always, even if sending it failed (i.e. the client went away mid-download; `true` works too) |

- `GET /cameras/:id/preview`
- `GET /cameras/:id/exit`

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

#### `/cameras/:id/storage`

- `GET /cameras/:id/storage`

    Returns information about the camera storages (i.e. memory cards), with values not reported by the camera driver set to `null`.

    Example response:

    ```json
    [
      {
        "base_dir": "/store_00010001",
        "label": "NIKON D3200 [Slot 1]",
        "description": null,
        "type": "removable_ram",
        "filesystem_type": "dcf",
        "access": "read_write",
        "writable": true,
        "capacity_kbytes": 15558144,
        "free_kbytes": 14936704,
        "free_images": 1835
      }
    ]
    ```

#### `/cameras/:id/config`

- `GET /cameras/:id/config`

    Parameters:

    | name     | value  | description                                                     |
    | -------- | ------ | --------------------------------------------------------------- |
    | `reload` | `true` | Reloads the camera configuration beforehand                     |
    | `flat`   | `true` | Returns one-dimensional configuration map, keyed by widget name |

    Example response:

    ```json
    {
      "name": "main",
      "label": "Camera and Driver Configuration",
      "info": null,
      "type": "Window",
      "children": [
        {
          "name": "settings",
          "label": "Camera Settings",
          "info": null,
          "type": "Section",
          "children": [
            {
              "name": "datetime",
              "label": "Camera Date and Time",
              "info": null,
              "type": "Date",
              "value": "2025-12-19T14:00:00Z",
              "readonly": false
            }
          ]
        },
        {
          "name": "imgsettings",
          "label": "Image Settings",
          "info": null,
          "type": "Section",
          "children": [
            {
              "name": "iso",
              "label": "ISO Speed",
              "info": null,
              "type": "Radio",
              "value": "400",
              "choices": [
                "100",
                "200",
                "400",
                "800"
              ],
              "readonly": false
            },
            {
              "name": "whitebalance",
              "label": "White Balance",
              "info": null,
              "type": "Radio",
              "value": "Automatic",
              "choices": [
                "Automatic",
                "Daylight",
                "Fluorescent",
                "Tungsten"
              ],
              "readonly": false
            }
          ]
        }
      ]
    }
    ```

    Example response (with `flat=true`):

    ```json
    {
      "datetime": {
        "name": "datetime",
        "label": "Camera Date and Time",
        "info": null,
        "type": "Date",
        "value": "2025-12-19T14:00:00Z",
        "readonly": false
      },
      "iso": {
        "name": "iso",
        "label": "ISO Speed",
        "info": null,
        "type": "Radio",
        "value": "400",
        "choices": [
          "100",
          "200",
          "400",
          "800"
        ],
        "readonly": false
      },
      "whitebalance": {
        "name": "whitebalance",
        "label": "White Balance",
        "info": null,
        "type": "Radio",
        "value": "Automatic",
        "choices": [
          "Automatic",
          "Daylight",
          "Fluorescent",
          "Tungsten"
        ],
        "readonly": false
      }
    }
    ```

- `PATCH /cameras/:id/config`

    Example request:

    ```sh
    curl \
        -X PATCH \
        -H "Accept: application/json" \
        -H "Content-Type: application/json" \
        -d '{"whitebalance": "Automatic", "iso": 800, "f-number": "f/4.5"}' \
        "http://localhost:3000/cameras/5a337150-30ba-40fd-adc2-b9ffacdad188/config"
    ```

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

#### `/cameras/:id/config/:widget`

- `GET /cameras/:id/config/:widget`

    The fields depend on the widget `type`: `Radio` and `Menu` widgets include `choices`, while the `Range` ones include `begin`, `end` and `step`.

    Example response:

    ```json
    {
      "name": "whitebalance",
      "label": "White Balance",
      "info": null,
      "type": "Radio",
      "value": "Automatic",
      "choices": [
        "Automatic",
        "Daylight",
        "Fluorescent",
        "Tungsten"
      ],
      "readonly": false
    }
    ```

- `PATCH /cameras/:id/config/:widget`

    Example request:

    ```sh
    curl \
        -X PATCH \
        -H "Accept: application/json" \
        -H "Content-Type: application/json" \
        -d '{"value": "Automatic"}' \
        "http://localhost:3000/cameras/5a337150-30ba-40fd-adc2-b9ffacdad188/config/whitebalance"
    ```

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

#### `/cameras/:id/fs`

- `GET /cameras/:id/fs`

    Example response:

    ```json
    {
      "path": "/",
      "name": "/",
      "root": true,
      "folders": [
        "store_00010001"
      ],
      "files": []
    }
    ```

- `GET /cameras/:id/fs/*path`

    Example response:

    ```json
    {
      "path": "/store_00010001/DCIM/100D3200",
      "name": "100D3200",
      "root": false,
      "folders": [],
      "files": [
        {
          "path": "/store_00010001/DCIM/100D3200/DSC_0001.JPG",
          "name": "DSC_0001.JPG",
          "info": {
            "type": "image/jpeg",
            "size": 12345678,
            "mtime": "2025-12-19T14:00:00Z",
            "readable": true,
            "removable": true,
            "width": 6016,
            "height": 4000
          }
        }
      ]
    }
    ```

- `DELETE /cameras/:id/fs/*path`

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

- `PUT /cameras/:id/fs/*path`

    Example request:

    ```sh
    curl \
        -X PUT \
        -H "Accept: application/json" \
        "http://localhost:3000/cameras/5a337150-30ba-40fd-adc2-b9ffacdad188/fs/store_00010001/DCIM007"
    ```

    Example response:

    ```json
    {
      "path": "/store_00010001/DCIM007",
      "name": "DCIM007",
      "root": false,
      "folders": [],
      "files": []
    }
    ```

#### `/cameras/:id/blob`

- `GET /cameras/:id/blob/*filepath`

    Parameters:

    | name       | value                                     | description                                                                                                                                           |
    | ---------- | ----------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
    | `download` | `true`                                    | Makes the browser download the image instead of displaying it                                                                                         |
    | `format`   | `auto`<br>`jpeg` / `webp` / `avif` / `png` | Returns the image in a given format, `auto` chooses between the original format, if it's supported by the browser, and falls back to `jpeg` otherwise |
    | `width`    | *integer*                                 | Returns the image scaled down to the given width                                                                                                      |
    | `height`   | *integer*                                 | Returns the image scaled down to the given height                                                                                                     |

    Supports downloading only a part of the file, via the [`Range`](https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Range) header (i.e. `Range: bytes=0-1023`), in which case only the requested part is read from the camera, where supported by its driver. Requests for multiple ranges (unless they overlap or adjoin, being served as a single one), as well as the ones converting the image (see `format`, `width` and `height`), are served the whole file instead.

    Example request:

    ```sh
    curl \
        -H "Range: bytes=0-1023" \
        "http://localhost:3000/cameras/5a337150-30ba-40fd-adc2-b9ffacdad188/blob/store_00010001/DCIM/100CANON/MVI_0001.MOV"
    ```

    Returns the file information instead of its content, when requested with the `Accept: application/json` header.

    Example response (with `Accept: application/json`):

    ```json
    {
      "path": "/store_00010001/DCIM/100D3200/DSC_0001.JPG",
      "name": "DSC_0001.JPG",
      "info": {
        "type": "image/jpeg",
        "size": 12345678,
        "mtime": "2025-12-19T14:00:00Z",
        "readable": true,
        "removable": true,
        "width": 6016,
        "height": 4000
      }
    }
    ```

- `DELETE /cameras/:id/blob/*filepath`

    Example response:

    ```http
    HTTP/1.1 204 No Content
    ```

- `PUT /cameras/:id/blob/*path`

    Example request:

    ```sh
    curl \
        -X PUT \
        -H "Accept: application/json" \
        -F file="@/path/to/file.jpg" \
        "http://localhost:3000/cameras/5a337150-30ba-40fd-adc2-b9ffacdad188/blob/store_00010001/DCIM007/IMG_0001.jpg"
    ```

    Example response (with `Accept: application/json`):

    ```json
    {
      "path": "/store_00010001/DCIM007/IMG_0001.jpg",
      "name": "IMG_0001.jpg",
      "info": {
        "type": "image/jpeg",
        "size": 12345678,
        "mtime": "2025-12-19T14:00:00Z",
        "readable": true,
        "removable": true,
        "width": 6016,
        "height": 4000
      }
    }
    ```

    Example response (otherwise):

    ```http
    HTTP/1.1 204 No Content
    ```

#### `/cameras/:id/zip`

- `GET /cameras/:id/zip`
- `GET /cameras/:id/zip/*path`

## Development

> [!TIP]
> You can use a smartphone for basic development and testing.

- Pass `DEBUG=1` in `shards build` step to compile-in the debug support. Afterwards you can use it by passing `DEBUG=1` env variable when running the server (`DEBUG=1 ./bin/server`)

## Contributing

1. Fork it (<https://github.com/Sija/gphoto2-web/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Sija](https://github.com/Sija) Sijawusz Pur Rahnama - creator, maintainer
