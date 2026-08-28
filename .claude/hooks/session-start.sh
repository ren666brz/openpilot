#!/bin/bash
# =============================================================================
# SessionStart hook for openpilot (Claude Code on the web)
#
# WHAT THIS DOES:
#   Installs the Python LINT + TYPECHECK toolchain pinned to the EXACT versions
#   openpilot's CI uses, so local results match CI:
#     - ruff 0.2.0   (CI pin: .pre-commit-config.yaml astral-sh/ruff-pre-commit v0.2.0)
#     - mypy 1.8.0   (CI pin: poetry.lock)
#   Tools are installed into an isolated venv and exposed on PATH via a small
#   symlink dir, so they do NOT shadow the system python3/pip.
#
# WHAT THIS DELIBERATELY DOES NOT DO (out of scope for a boot hook):
#   - No scons / Qt / capnp / C++ build      (needs ~70 apt pkgs, ~30 min compile)
#   - No git submodule init                   (7 submodules)
#   - No apt installs of the C++ toolchain
#   - No `poetry install` of the 342-package dep set
#   - No full pytest suite
#   Those require the full CI/Docker image and are intentionally excluded.
#
# CONSEQUENCE: ruff lint works and matches CI exactly. mypy is installed at the
#   CI-pinned version but cannot run until the Python deps are installed
#   (pyproject.toml configures the numpy.typing.mypy_plugin, which needs the
#   dep set). Enabling mypy fully = `poetry install`, which is CI/Docker territory.
#
# Runs SYNCHRONOUSLY (no async line): the session waits until the toolchain is
#   ready, trading slower start for a guaranteed-ready environment.
# =============================================================================
set -euo pipefail

# Only run in the Claude Code on the web (remote) environment.
if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

VENV="$HOME/.cache/openpilot-hook-venv"
BINDIR="$HOME/.cache/openpilot-hook-bin"
RUFF_VERSION="0.2.0"   # keep in sync with .pre-commit-config.yaml
MYPY_VERSION="1.8.0"   # keep in sync with poetry.lock

# 1. Create the isolated venv once (cached across sessions after first run).
if [ ! -x "$VENV/bin/pip" ]; then
  python3 -m venv "$VENV"
fi

# 2. Install/verify the CI-pinned tools. pip is a fast no-op when satisfied,
#    so this is safe and cheap to re-run (idempotent).
"$VENV/bin/pip" install --quiet --disable-pip-version-check \
  "ruff==${RUFF_VERSION}" "mypy==${MYPY_VERSION}"

# 3. Expose only ruff + mypy on PATH (symlink dir avoids shadowing system python).
mkdir -p "$BINDIR"
ln -sf "$VENV/bin/ruff" "$BINDIR/ruff"
ln -sf "$VENV/bin/mypy" "$BINDIR/mypy"
export PATH="$BINDIR:$PATH"

# 4. Persist PATH for the rest of the session (guard against duplicate appends).
if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  LINE="export PATH=\"$BINDIR:\$PATH\""
  if ! grep -qsF "$LINE" "$CLAUDE_ENV_FILE"; then
    echo "$LINE" >> "$CLAUDE_ENV_FILE"
  fi
fi

echo "openpilot session-start hook ready: $("$BINDIR/ruff" --version), $("$BINDIR/mypy" --version | cut -d' ' -f1-2)"
echo "  lint:  ruff check <file>            (matches CI)"
echo "  type:  mypy --local-partial-types --explicit-package-bases <file>"
echo "         (requires Python deps: 'poetry install' — out of boot-hook scope)"
