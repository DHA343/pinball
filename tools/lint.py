"""Run gdformat and gdlint on GDScript files."""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

EXCLUDED_ADDONS: frozenset[str] = frozenset({"godot_ai"})
CHUNK_SIZE = 100


def is_excluded_dir(directory: Path, project_root: Path) -> bool:
    if directory == project_root:
        return False
    if directory.name.startswith("."):
        return True
    if (directory / ".gdignore").is_file():
        return True
    try:
        rel = directory.relative_to(project_root)
    except ValueError:
        return False
    parts = rel.parts
    if len(parts) >= 2 and parts[0] == "addons" and parts[1] in EXCLUDED_ADDONS:
        return True
    return False


def collect_gd_files(project_root: Path, base_dir: Path | None = None) -> list[Path]:
    start = base_dir if base_dir is not None else project_root
    results: list[Path] = []
    for root, dirs, files in os.walk(start):
        root_path = Path(root)
        dirs[:] = sorted(
            d for d in dirs if not is_excluded_dir(root_path / d, project_root)
        )
        for name in sorted(files):
            if name.endswith(".gd"):
                results.append(root_path / name)
    return results


def resolve_targets(raw_paths: list[str], project_root: Path) -> tuple[list[Path], list[str]]:
    if not raw_paths:
        return collect_gd_files(project_root), []

    targets: list[Path] = []
    errors: list[str] = []
    seen: set[Path] = set()

    for raw in raw_paths:
        candidate = Path(raw)
        if not candidate.is_absolute():
            cwd_candidate = (Path.cwd() / candidate).resolve()
            root_candidate = (project_root / candidate).resolve()
            if cwd_candidate.exists():
                candidate = cwd_candidate
            elif root_candidate.exists():
                candidate = root_candidate
            else:
                errors.append(f"Target not found: {raw}")
                continue
        else:
            candidate = candidate.resolve()
            if not candidate.exists():
                errors.append(f"Target not found: {raw}")
                continue

        if candidate.is_dir():
            for gd_file in collect_gd_files(project_root, candidate):
                resolved = gd_file.resolve()
                if resolved not in seen:
                    seen.add(resolved)
                    targets.append(resolved)
        elif candidate.suffix == ".gd":
            if candidate not in seen:
                seen.add(candidate)
                targets.append(candidate)
        else:
            print(f"[lint] Skip non-GDScript file: {raw}", file=sys.stderr, flush=True)

    return targets, errors


def resolve_tool_command(tool_name: str, project_root: Path) -> list[str] | None:
    venv_candidates = [
        project_root / ".venv" / "Scripts" / f"{tool_name}.exe",
        project_root / ".venv" / "Scripts" / tool_name,
        project_root / ".venv" / "bin" / tool_name,
    ]
    for candidate in venv_candidates:
        if candidate.is_file():
            return [str(candidate)]

    on_path = shutil.which(tool_name)
    if on_path:
        return [on_path]

    uvx = shutil.which("uvx")
    if uvx:
        return [uvx, "--from", "gdtoolkit>=4,<5", tool_name]

    return None


def build_tool_env(base_cmd: list[str], project_root: Path) -> dict[str, str]:
    env = os.environ.copy()
    exe_name = Path(base_cmd[0]).name.lower()
    if os.name == "nt" and not exe_name.startswith("uvx"):
        venv_dir = project_root / ".venv"
        if venv_dir.is_dir():
            cache_base = venv_dir / ".cache"
            cache_base.mkdir(parents=True, exist_ok=True)
        else:
            cache_base = Path(tempfile.gettempdir())
        env["LOCALAPPDATA"] = str(cache_base)
    return env


def run_chunked(
    base_cmd: list[str],
    extra_args: list[str],
    targets: list[Path],
    project_root: Path,
) -> int:
    exit_code = 0
    env = build_tool_env(base_cmd, project_root)
    for i in range(0, len(targets), CHUNK_SIZE):
        chunk = [str(p) for p in targets[i : i + CHUNK_SIZE]]
        cmd = [*base_cmd, *extra_args, *chunk]
        completed = subprocess.run(cmd, cwd=project_root, env=env, check=False)
        if completed.returncode != 0:
            exit_code = completed.returncode
    return exit_code


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run gdformat (--check by default) and gdlint on GDScript files."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        help="Target .gd files or directories (defaults to all project .gd files).",
    )
    parser.add_argument(
        "--fix",
        action="store_true",
        help="Format files in place with gdformat instead of --check.",
    )
    parser.add_argument(
        "--project",
        type=Path,
        default=None,
        help="Godot project root directory (defaults to parent of tools/).",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    project_root = (
        args.project.resolve()
        if args.project is not None
        else Path(__file__).resolve().parent.parent
    )

    targets, target_errors = resolve_targets(args.paths, project_root)
    if target_errors:
        for err in target_errors:
            print(f"[lint] ERROR: {err}", file=sys.stderr, flush=True)
        return 1

    if not targets:
        print("[lint] No GDScript files to check.", flush=True)
        return 0

    gdformat_cmd = resolve_tool_command("gdformat", project_root)
    gdlint_cmd = resolve_tool_command("gdlint", project_root)
    if gdformat_cmd is None or gdlint_cmd is None:
        print(
            "[lint] ERROR: gdformat/gdlint not found in .venv, PATH, or uvx.\n"
            "Install gdtoolkit (e.g. `uv tool install gdtoolkit` or into `.venv`).",
            file=sys.stderr,
            flush=True,
        )
        return 2

    format_args = [] if args.fix else ["--check"]
    format_label = "gdformat" if args.fix else "gdformat --check"
    print(f"[lint] Running {format_label} on {len(targets)} file(s)...", flush=True)
    format_rc = run_chunked(gdformat_cmd, format_args, targets, project_root)

    print(f"[lint] Running gdlint on {len(targets)} file(s)...", flush=True)
    lint_rc = run_chunked(gdlint_cmd, [], targets, project_root)

    if format_rc != 0 or lint_rc != 0:
        print(
            f"[lint] FAILED (gdformat={format_rc}, gdlint={lint_rc}).",
            file=sys.stderr,
            flush=True,
        )
        return 1

    print("[lint] OK", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
