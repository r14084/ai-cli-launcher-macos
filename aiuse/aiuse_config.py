"""Account configuration shared by ai-usage-dashboard, claude-pick and codex-pick.

The file is $AIUSE_CONFIG, or ~/.config/aiuse/config.json (see config.example.json):

    {
      "claude": {"claude-1": null, "claude-2": "~/.claude-2"},
      "codex":  {"codex-1": "~/.codex", "codex-2": "~/.codex-2"},
      "grok":   {"grok": "~/.grok"},
      "agy": true,
      "codex_pick_plans": ["pro"]
    }

  claude  profile name -> CLAUDE_CONFIG_DIR. null = the default account (CLAUDE_CONFIG_DIR
          unset, ~/.claude + ~/.claude.json). Don't write "~/.claude" for the default account:
          Claude Code keeps a separately named Keychain entry whenever CLAUDE_CONFIG_DIR is set.
  codex   profile name -> CODEX_HOME (the folder holding auth.json and sessions/).
  grok    profile name -> Grok Build home (~/.grok).
  agy     show the Antigravity CLI quota (default: when `agy` is on PATH).
  codex_pick_plans  ChatGPT plans codex-pick may choose (default: any plan).

A key left out of the file falls back to the CLI's default location when it exists, so with
no config file at all you get one row per installed CLI. Use {} to hide a CLI.
"""
import json
import os
import shutil
from pathlib import Path

HOME = Path.home()
PATH = Path(os.environ.get("AIUSE_CONFIG") or HOME / ".config" / "aiuse" / "config.json").expanduser()


def _load():
    try:
        data = json.loads(PATH.read_text())
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as exc:
        raise SystemExit(f"aiuse: can't read {PATH}: {exc}")
    if not isinstance(data, dict):
        raise SystemExit(f"aiuse: {PATH} must contain a JSON object")
    return data


CONFIG = _load()


def _path(value):
    return Path(os.path.expanduser(str(value))) if value else None


def _profiles(key, default):
    section = CONFIG.get(key)
    if section is None:
        return default
    if not isinstance(section, dict):
        raise SystemExit(f'aiuse: "{key}" in {PATH} must map profile names to folders')
    return {str(name): _path(value) for name, value in section.items()}


def claude_profiles():
    """name -> CLAUDE_CONFIG_DIR (None = the default account)."""
    found = (HOME / ".claude").is_dir() or (HOME / ".claude.json").exists()
    return _profiles("claude", {"claude": None} if found else {})


def codex_profiles():
    """name -> CODEX_HOME."""
    default = HOME / ".codex"
    return {name: path or default
            for name, path in _profiles("codex", {"codex": default} if default.is_dir() else {}).items()}


def grok_profiles():
    """name -> Grok Build home."""
    default = HOME / ".grok"
    return {name: path or default
            for name, path in _profiles("grok", {"grok": default} if default.is_dir() else {}).items()}


def agy_enabled():
    value = CONFIG.get("agy")
    return shutil.which("agy") is not None if value is None else bool(value)


def codex_pick_plans():
    """Plans codex-pick may choose, lower-cased, or None for any plan."""
    plans = CONFIG.get("codex_pick_plans")
    return {str(p).lower() for p in plans} if plans else None
