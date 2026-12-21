"""Shared stdlib helpers for the Antigravity and Codex plugin installers."""

from __future__ import annotations

import os
import re
from pathlib import Path

FRONTMATTER_RE = re.compile(r"^---\n(.*?)\n---\n", re.DOTALL)


def parse_frontmatter(text: str) -> dict[str, object]:
    """
    Parse the minimal YAML frontmatter subset used by plugin agent definitions.

    :param text: full Markdown content of an agent file.
    :return: dictionary of scalar strings and string lists parsed from frontmatter.
    """
    match = FRONTMATTER_RE.match(text)

    if match is None:
        return {}

    result: dict[str, object] = {}
    current_list_key: str | None = None

    for raw_line in match.group(1).split("\n"):
        stripped = raw_line.strip()

        if not stripped or stripped.startswith("#"):
            continue

        if current_list_key is not None and stripped.startswith("- "):
            items = result[current_list_key]

            if isinstance(items, list):
                items.append(stripped[2:].strip().strip("'\""))

            continue

        current_list_key = None

        if ":" not in raw_line:
            continue

        key, val = raw_line.split(":", 1)
        key = key.strip()
        val = val.strip()

        if not val:
            result[key] = []
            current_list_key = key
        else:
            result[key] = val.strip("'\"")

    return result


def agent_pointer_lines(agent_path: Path, source: Path, skills: object) -> list[str]:
    """
    Build the instruction lines pointing a generated subagent stub at its canonical source file.

    :param agent_path: path to the canonical agent Markdown file under ``agents/``.
    :param source: resolved path to ``plugins/dev-team``.
    :param skills: ``skills:`` frontmatter value, or None when omitted.
    :return: list of Markdown instruction lines referencing ``agent_path`` and any preloaded skills.
    """
    lines = [
        f"Plugin root (`CLAUDE_PLUGIN_ROOT`): `{source}`",
        "",
        f"Read `{agent_path}` now and follow every instruction verbatim, resolving `${{CLAUDE_PLUGIN_ROOT}}` to `{source}`.",
    ]

    if isinstance(skills, list) and skills:
        skill_paths = ", ".join(f"`{source / 'skills' / skill / 'SKILL.md'}`" for skill in skills)
        lines.extend(["", f"Preloaded skill(s): read {skill_paths} before starting."])

    return lines


def write_no_follow(path: Path, content: str) -> None:
    """
    Write UTF-8 text to ``path`` without following symlinks.

    :param path: destination regular file path.
    :param content: UTF-8 string content to write.
    :raises RuntimeError: when ``path`` is a symlink or directory.
    """
    if path.is_symlink():
        raise RuntimeError(f"refusing to write through symlink: {path}.")
    if path.is_dir():
        raise RuntimeError(f"refusing to overwrite directory with file: {path}.")

    flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(path, flags, 0o644)

    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(content)
