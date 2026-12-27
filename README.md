# devcontainer-features

Dev Container Features by aetos382.

| Feature | Description |
|---|---|
| [apt-mirror](src/apt-mirror) | Points the default apt sources of Ubuntu and Debian at a different mirror. |
| [claude-code](src/claude-code) | Installs the Claude Code CLI with signature and checksum verification, and optionally persists its settings, credentials, and session history across container rebuilds. |
| [codex](src/codex) | Installs the OpenAI Codex CLI, verifying the Sigstore signature of the release package, and optionally persists its settings, credentials, and session history across container rebuilds. |
| [locale](src/locale) | Generates a UTF-8 locale and sets LANG for login shells. |
| [shellcheck](src/shellcheck) | Installs ShellCheck from its GitHub release archive, verifying it against a pinned sha256 digest, and configures the VS Code ShellCheck extension to use it. |
| [timezone](src/timezone) | Sets the system timezone by pointing /etc/localtime at the requested zoneinfo entry. |
