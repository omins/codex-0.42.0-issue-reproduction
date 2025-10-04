"""Utilities that prepare the Codex CLI for execution inside AWS Lambda."""

from __future__ import annotations

import logging
import os
import shutil
import subprocess
import tempfile
from functools import lru_cache

LOGGER = logging.getLogger(__name__)


@lru_cache(maxsize=1)
def ensure_writable_codex_home() -> str:
    """Prepare a writable Codex home directory and return its path.

    The Codex CLI attempts to persist rollout artifacts alongside its
    configuration. Lambda mounts the application bundle as read-only at
    ``$LAMBDA_TASK_ROOT`` so we use ``/tmp`` for all writable state,
    copying the pre-built ``config.toml`` on cold start.
    """

    target_home = os.environ.get("CODEX_HOME")
    if not target_home:
        target_home = os.path.join(tempfile.gettempdir(), "codex-home")
        os.environ["CODEX_HOME"] = target_home

    os.makedirs(target_home, exist_ok=True)

    readonly_root = os.environ.get("LAMBDA_TASK_ROOT")
    if readonly_root:
        readonly_codex = os.path.join(readonly_root, ".codex")
        src_config = os.path.join(readonly_codex, "config.toml")
        dest_config = os.path.join(target_home, "config.toml")

        if os.path.isfile(src_config) and not os.path.isfile(dest_config):
            try:
                shutil.copy2(src_config, dest_config)
            except OSError as exc:
                LOGGER.warning("Failed to copy Codex config to writable home: %s", exc)

    _ensure_codex_login(target_home)

    return target_home


def _ensure_codex_login(codex_home: str) -> None:
    api_key = os.environ.get("OPENAI_API_KEY")
    if not api_key:
        LOGGER.warning("OPENAI_API_KEY not found in environment, skipping codex login")
        return

    credentials_path = os.path.join(codex_home, "credentials.toml")
    if os.path.isfile(credentials_path):
        LOGGER.debug("Codex credentials already exist, skipping login")
        return

    try:
        result = subprocess.run(
            ["codex", "login", "--api-key", api_key],
            capture_output=True,
            text=True,
            check=True,
            timeout=30,
        )
        LOGGER.info("Codex login successful")
        if result.stdout:
            LOGGER.debug("Login output: %s", result.stdout)
    except subprocess.CalledProcessError as exc:
        LOGGER.error("Codex login failed: %s", exc.stderr)
    except subprocess.TimeoutExpired:
        LOGGER.error("Codex login timed out")
    except FileNotFoundError:
        LOGGER.error("Codex binary not found in PATH")
