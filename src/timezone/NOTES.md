## How it works

- Installs the `tzdata` package with `apt-get` if the requested zone is not already present under `/usr/share/zoneinfo`.
- Symlinks `/etc/localtime` to `/usr/share/zoneinfo/<timezone>` and writes `<timezone>` to `/etc/timezone`, the same two files `dpkg-reconfigure tzdata` updates.
- Running the feature a second time on the same image follows the later run: both files are rewritten for its time zone.

## Requirements

- The `tzdata` package. On images with `apt-get`, it is installed automatically when the requested zone is missing and remains installed afterward. On images without `apt-get`, provide it yourself.

## Limitations

- Tested on Ubuntu 26.04, Ubuntu 24.04, Debian 13, and Debian 12, on `amd64` and `arm64`. Other distributions are not tested.
- `timezone` must be a name from the IANA Time Zone Database (e.g. `Asia/Tokyo`, `Etc/UTC`); the feature fails if no matching entry exists under `/usr/share/zoneinfo`.
- The `TZ` environment variable is not set. It is not needed for the system timezone to take effect, but if a process should use a different zone than the container's, set `TZ` yourself (for example through `containerEnv`).
