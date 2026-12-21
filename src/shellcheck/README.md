
# ShellCheck (shellcheck)

Installs ShellCheck from its GitHub release archive, verifying the archive against a sha256 digest pinned in this feature, and configures the VS Code ShellCheck extension to use it.

## Example Usage

```json
"features": {
    "ghcr.io/aetos382/devcontainer-features/shellcheck:1": {}
}
```



## Customizations

### VS Code Extensions

- `timonwong.shellcheck`

## How it works

- Downloads `shellcheck-<version>.linux.<arch>.tar.gz` from ShellCheck's GitHub releases, verifies it against the sha256 digest pinned in `install.sh`, and installs the binary to `/usr/local/bin/shellcheck` (owned by root, mode 755).
- ShellCheck publishes no checksum files or signatures, so the pinned digests are sha256 digests of the release assets as they were when this feature version was prepared; for a new ShellCheck version, Renovate computes them from the assets it downloads. They detect a download that was corrupted or substituted after this feature version was released. They do not protect against a release asset that had already been tampered with when its digest was taken.
- The downloaded binary is run once before it is installed, so that a binary that cannot run on the image fails the build instead of landing on `PATH`. The version it reports is not checked separately, because the digest already pins the exact bytes.
- The VS Code ShellCheck extension (`timonwong.shellcheck`) is added, with `shellcheck.executablePath` pointed at the installed binary so that the extension does not fall back to the copy it bundles.
- Running the feature a second time on the same image installs the same binary over the first. The feature has no options, so the result is the same.

## Versioning

This feature has no `version` option. Each release of the feature installs exactly one ShellCheck version, currently **0.12.0**, so that only one set of digests has to be maintained. A new ShellCheck release is picked up by releasing a new version of this feature: Renovate proposes the new version together with its digests in this repository.

A ShellCheck update always raises the minor version of this feature, whichever part of ShellCheck's own version changed. ShellCheck does not state that it follows semantic versioning, and its patch releases have added warnings too, so its version does not tell whether an update can affect you. The major version is raised only for incompatible changes to the feature itself, and the patch version only for fixes that leave the ShellCheck version unchanged. The one exception is 1.0.1, which moved from ShellCheck 0.11.0 to 0.12.0.

A new ShellCheck version can report warnings that the previous one did not, and a CI job that runs ShellCheck can then fail. With a reference to the major version only (`:1`), such updates arrive without any change on your side. To decide yourself when to take them, refer to the minor version as well (such as `:1.1`) or commit `devcontainer-lock.json`.

Because `devcontainer-lock.json` pins the feature version, it pins the ShellCheck version as well. Dependabot's `devcontainers` ecosystem proposes feature updates, and with them ShellCheck updates.

## Requirements

- The install runs as root, which the dev container build does by default.
- `curl`, `ca-certificates`, `tar`, and `gzip` are needed to download and unpack the archive. On images with `apt-get`, the missing ones are installed automatically and remain installed afterward.
- `sha256sum`, `install`, `mktemp`, and `cut` (coreutils) are assumed to be present and are not checked beforehand.
- On images without `apt-get`, provide all of the above yourself. The feature fails with a message naming what is missing among `curl`, `tar`, and `gzip`, but only warns when no CA bundle is found at `/etc/ssl/certs/ca-certificates.crt`, since such an image may keep its trust store elsewhere.
- The ShellCheck binary is statically linked and needs nothing at runtime.

## Limitations

- Tested on Ubuntu 26.04, Ubuntu 24.04, Debian 13, and Debian 12. Other distributions are not tested.
- Linux only, on `x86_64` and `aarch64`, the architectures it is tested on. Upstream also publishes `riscv64` and 32-bit ARM builds, but this feature fails on those architectures rather than install what it does not test.


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/aetos382/devcontainer-features/blob/main/src/shellcheck/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
