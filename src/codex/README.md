
# Codex CLI (codex)

Installs the OpenAI Codex CLI from its GitHub release, verifying the Sigstore signature of the release package, and optionally persists settings, credentials, and session history across container rebuilds using a named volume scoped to the dev container.

## Example Usage

```json
"features": {
    "ghcr.io/aetos382/devcontainer-features/codex:1": {}
}
```

## Options

| Options Id | Description | Type | Default Value |
|-----|-----|-----|-----|
| version | Version of the Codex CLI to install. Either 'latest' or an exact version such as '0.180.0', with or without a leading 'v'. Exact versions must be 0.155.0 or later, the first release with a signed package. | string | latest |
| persistence | Persist Codex settings, credentials, and session history by pointing CODEX_HOME at a named volume scoped to the dev container. | boolean | true |

## Customizations

### VS Code Extensions

- `openai.chatgpt`

## How it works

### Installing the CLI

- The release package (`codex-package-<target>.tar.gz`) comes from the [GitHub releases of openai/codex](https://github.com/openai/codex/releases). It holds the CLI and the helpers it ships with, such as `rg` and `bwrap`. `latest` resolves through the redirect of the repository's latest-release page, not through the rate-limited GitHub API; an exact version is used as given.
- The Sigstore signature of the package is verified with [cosign](https://github.com/sigstore/cosign). It has to come from the release workflow of openai/codex, `.github/workflows/rust-release.yml`, running on the tag of the version being installed. A package signed by anyone else, or for another version, is refused.
- cosign itself is downloaded for the verification only, checked against a SHA256 digest pinned in `install.sh`, and removed afterward.
- The package is unpacked into `/usr/local/lib/codex`, owned by root, after its `codex` has been run once to confirm that it reports the expected version. `/usr/local/bin/codex` links to it, so every user in the container can run it.
- The official installer (`install.sh` of the release) is deliberately not used. It checks the package against SHA256 digests published with the same release, not against the signature, and it installs under a single user's home directory.
- Exact versions must be 0.155.0 or later. Earlier releases publish no signature for the package, and this Feature refuses to install what it cannot verify.

### Persisting settings

- A named volume `codex-${devcontainerId}` is mounted at `/var/lib/codex`. Each dev container gets its own volume, so settings and credentials are not shared between dev containers.
- `CODEX_HOME` defaults to the mount point through `/etc/profile.d/codex.sh`. Codex then keeps there what it would otherwise keep in `~/.codex`, such as `config.toml`, `auth.json`, and the session history.
- The mount point is owned by the remote user. Ownership is set at build time and re-checked by the Feature's entrypoint on every container start, so it follows UID changes made by `updateRemoteUserUID`. If the entrypoint could not fix ownership (for example, because the container does not run as root), `postCreateCommand` retries recursively with passwordless `sudo`, and fails with an error if the mount point or its contents are still not owned by the remote user.

### Running twice on one image

The later run wins, for the CLI and for `persistence` alike: it replaces the installed version with the one it resolves, and `persistence: false` after an earlier run with `true`, such as one in a prebuilt base image, removes the profile.d snippet and the marker that run left, and the mount point when it is empty. What the volume holds is not touched.

## Sandbox

Codex isolates the commands it runs with bubblewrap, which needs to create user namespaces. Docker's default seccomp profile does not allow that, so in a container with Docker's default settings these commands fail with `bwrap: No permissions to create a new namespace`. This Feature does not change the container's security settings, because a Feature cannot make them optional. Choose one of these yourself:

- **Let the sandbox work** by turning off the seccomp profile in `devcontainer.json`. This removes a layer of protection between the kernel and every process in the container, not only Codex:

  ```json
  "securityOpt": ["seccomp=unconfined"]
  ```

  On a host whose Docker applies its default AppArmor profile to containers, such as Docker Engine on Ubuntu, that profile denies the mounts bubblewrap makes, so the sandbox is expected to need it turned off as well, at the cost of another layer of protection. This has not been tested on such a host:

  ```json
  "securityOpt": ["seccomp=unconfined", "apparmor=unconfined"]
  ```

- **Rely on the container alone** and run Codex without its sandbox, for example with `sandbox_mode = "danger-full-access"` in `config.toml`. Commands can then reach everything the remote user can reach in the container, including the workspace and any credentials in it.

Some environments, such as privileged containers, allow user namespaces already and need neither. To find out, run `codex sandbox -- /bin/echo ok`.

## Updating

Rebuild the dev container to move to a newer version. `codex update` does not work with this installation; it reports that it could not detect the installation method. Codex may still announce new versions when it starts; set `check_for_update_on_startup = false` in `config.toml` to turn that off.

## Credentials

Do not put an API key in `devcontainer.json`. Log in with `codex login` (`codex login --device-auth` where a browser cannot reach the container), or pass the key at runtime, for example as a Codespaces secret or through `remoteEnv` from a variable of the host.

## Requirements

- `curl`, `ca-certificates`, `tar`, `gzip`, and `sha256sum` (coreutils) are needed to download and verify the release. The missing ones are installed automatically with `apt-get` and remain installed afterward. Without `apt-get`, the Feature fails when one is missing.
- The build needs to reach `github.com`, the host that GitHub redirects release downloads to, and Sigstore's trust root at `tuf-repo-cdn.sigstore.dev`.
- About 500 MB in the image for the installed package, and about 1 GB of temporary space during the build.
- The install runs as root and needs `_REMOTE_USER`, both of which the devcontainer CLI provides.

## Limitations

- Tested on Ubuntu 26.04, Ubuntu 24.04, Debian 13, and Debian 12, on `amd64` and `arm64`. Other distributions are not tested.
- Codex's sandbox does not work with Docker's default settings; see [Sandbox](#sandbox).
- `persistence` cannot control the mount. A Feature's `mounts` is a static array, so the named volume is created even with `persistence: false`; the Feature simply leaves it unused and does not set `CODEX_HOME`.
- If the volume is empty and `~/.codex` already exists, for example because it is bind-mounted from the host or is part of the base image, `postCreateCommand` fails rather than leave those settings unused without a word. To use such a `~/.codex`, set `persistence` to `false`.
- If `CODEX_HOME` is already set (via Dockerfile `ENV` or `containerEnv`) to a different path, your value is kept and this Feature persists nothing. A warning is printed from `postCreateCommand`.
- `CODEX_HOME` is delivered through `/etc/profile.d`. It does not reach processes when `"userEnvProbe": "none"` is set, and it is not read at all if the remote user's login shell is zsh (Debian/Ubuntu's zsh does not source `/etc/profile.d` by default). A warning is printed from `postCreateCommand` in this case as well.
- The mount point cannot be changed.
- The volume contents are not visible from the VS Code file explorer. To reset them, find the exact volume name with `docker volume ls --filter name=codex-`, remove the container that uses it, and run `docker volume rm <volume>`.


---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/aetos382/devcontainer-features/blob/main/src/codex/devcontainer-feature.json).  Add additional notes to a `NOTES.md`._
