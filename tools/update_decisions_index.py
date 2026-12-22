#!/usr/bin/env python3
"""docs/decisions/ 配下の YAML frontmatter から INDEX.md を自動生成する。"""

from __future__ import annotations

import re
import sys
from collections import defaultdict
from pathlib import Path

DECISION_FILE_RE = re.compile(r"^(\d{4})-.+\.md$")
YAML_LIST_ITEM_RE = re.compile(r"^-\s+(.+)$")


def normalize_path(raw: str, filename: str) -> str:
    value = raw.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
        value = value[1:-1].strip()
    value = value.replace("\\", "/")
    if not value:
        raise ValueError(f"{filename}: paths に空の値が指定されています")

    while value.startswith("./"):
        value = value[2:]
    value = value.lstrip("/")
    if value in ("", "."):
        return "./"
    return value.rstrip("/") + "/"


def parse_paths(file_path: Path) -> list[str]:
    text = file_path.read_text(encoding="utf-8-sig")
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise ValueError(f"{file_path.name}: YAML frontmatter が先頭にありません")

    end_index = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end_index = i
            break
    if end_index is None:
        raise ValueError(f"{file_path.name}: YAML frontmatter の終端 '---' がありません")

    fm_lines = lines[1:end_index]
    paths: list[str] = []
    in_paths = False

    for line in fm_lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue

        if not line[0].isspace() and ":" in stripped:
            key, rest = stripped.split(":", 1)
            key = key.strip()
            rest = rest.strip()
            if key == "paths":
                if rest.startswith("[") and rest.endswith("]"):
                    inner = rest[1:-1].strip()
                    if inner:
                        for item in inner.split(","):
                            paths.append(normalize_path(item, file_path.name))
                    in_paths = False
                elif rest == "":
                    in_paths = True
                else:
                    paths.append(normalize_path(rest, file_path.name))
                    in_paths = False
            else:
                in_paths = False
            continue

        if in_paths:
            match = YAML_LIST_ITEM_RE.match(stripped)
            if match:
                paths.append(normalize_path(match.group(1), file_path.name))

    if not paths:
        raise ValueError(f"{file_path.name}: frontmatter に 'paths' が指定されていません")

    return list(dict.fromkeys(paths))


def check_duplicate_numbers(decisions_dir: Path) -> list[str]:
    seen: dict[str, list[str]] = defaultdict(list)
    targets = [decisions_dir]
    archive_dir = decisions_dir / "archive"
    if archive_dir.is_dir():
        targets.append(archive_dir)

    for directory in targets:
        for p in sorted(directory.iterdir()):
            if not p.is_file():
                continue
            match = DECISION_FILE_RE.match(p.name)
            if match:
                rel = p.relative_to(decisions_dir).as_posix()
                seen[match.group(1)].append(rel)

    errors: list[str] = []
    for num, files in sorted(seen.items()):
        if len(files) > 1:
            errors.append(f"番号 {num} が重複しています: {', '.join(files)}")
    return errors


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    decisions_dir = repo_root / "docs" / "decisions"
    if not decisions_dir.is_dir():
        print(f"エラー: {decisions_dir} が見つかりません", file=sys.stderr)
        return 1

    errors = check_duplicate_numbers(decisions_dir)

    decision_files = sorted(
        p for p in decisions_dir.iterdir()
        if p.is_file() and DECISION_FILE_RE.match(p.name)
    )

    by_path: dict[str, list[str]] = defaultdict(list)

    for file_path in decision_files:
        try:
            paths = parse_paths(file_path)
        except ValueError as exc:
            errors.append(str(exc))
            continue

        for p in paths:
            if p != "./":
                target = (repo_root / p.rstrip("/")).resolve()
                try:
                    target.relative_to(repo_root)
                except ValueError:
                    errors.append(
                        f"{file_path.name}: プロジェクト外のパス '{p}' は指定できません"
                    )
                    continue
                if not target.is_dir():
                    errors.append(
                        f"{file_path.name}: 指定されたディレクトリ '{p}' が存在しません"
                    )
                    continue
            by_path[p].append(file_path.name)

    if errors:
        for err in errors:
            print(f"エラー: {err}", file=sys.stderr)
        return 1

    out_lines: list[str] = [
        "<!-- このファイルは tools/update_decisions_index.py により自動生成されます。手動で編集しないでください。 -->",
        "",
        "# Decisions Index",
    ]

    for path_key in sorted(by_path.keys()):
        out_lines.append("")
        out_lines.append(f"## {path_key}")
        for filename in sorted(by_path[path_key]):
            out_lines.append(f"- {filename}")

    out_lines.append("")
    index_path = decisions_dir / "INDEX.md"
    index_path.write_text("\n".join(out_lines), encoding="utf-8", newline="\n")
    print(f"更新しました: {index_path.relative_to(repo_root)} ({len(decision_files)} 件)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
