"""Verify Godot project integrity via static checks and headless loading."""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

EXCLUDED_ADDONS: frozenset[str] = frozenset({"godot_ai"})
LOAD_EXTENSIONS: frozenset[str] = frozenset({".gd", ".tscn", ".tres"})
SHADER_EXTENSIONS: frozenset[str] = frozenset({".gdshader", ".gdshaderinc"})

BLOCK_COMMENT_RE = re.compile(r"/\*.*?\*/", re.DOTALL)
LINE_COMMENT_RE = re.compile(r"//.*?$", re.MULTILINE)
SHADER_INCLUDE_RE = re.compile(r'^\s*#include\s+"([^"]+)"', re.MULTILINE)
PACKED_STRING_ITEM_RE = re.compile(r'"([^"]*)"')
GODOT_ERROR_RE = re.compile(
    r"(?:^|\s)(?:SCRIPT ERROR:|ERROR:|Parse Error:|Compile Error:|\[verify_project\] ERROR:)"
)
GODOT_WARNING_RE = re.compile(r"(?:^|\s)WARNING:")
GDSCRIPT_WARNING_AT_RE = re.compile(r"^at:\s+.*\((res://.+\.gd):\d+\)")
RESOURCE_UID_WARNING_RE = re.compile(r"\binvalid UID\b", re.IGNORECASE)
RES_PATH_RE = re.compile(r"res://[^\s:\"'()]+")
VERIFY_MARKER_RE = re.compile(r"\[verify_project\] Checked=(\d+) Failed=(\d+)")
GODOT_EDITOR_NAME_RE = re.compile(r"^godot(?:4)?(?:[._-].*)?(?:\.exe)?$", re.IGNORECASE)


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


def walk_project_files(
    project_root: Path, extensions: frozenset[str]
) -> list[Path]:
    results: list[Path] = []
    for root, dirs, files in os.walk(project_root):
        root_path = Path(root)
        dirs[:] = sorted(
            d for d in dirs if not is_excluded_dir(root_path / d, project_root)
        )
        for name in sorted(files):
            path = root_path / name
            if path.suffix in extensions:
                results.append(path)
    return results


def to_res_path(path: Path, project_root: Path) -> str:
    rel = path.relative_to(project_root).as_posix()
    return f"res://{rel}"


def normalize_path_str(path_str: str) -> str:
    return os.path.normcase(os.path.normpath(path_str)).rstrip("\\/")


def _natural_sort_key(text: str) -> list[tuple[int, int | str]]:
    parts = re.split(r"(\d+)", text)
    return [
        (0, int(part)) if part.isdigit() else (1, part.lower())
        for part in parts
        if part
    ]


def resolve_godot_bin(explicit: str | None) -> Path | None:
    if explicit:
        candidate = Path(explicit)
        if candidate.is_file():
            return candidate
        found = shutil.which(explicit)
        return Path(found) if found else None

    env_bin = os.environ.get("GODOT_BIN")
    if env_bin:
        candidate = Path(env_bin)
        if candidate.is_file():
            return candidate
        found = shutil.which(env_bin)
        return Path(found) if found else None

    for name in ("godot4_console", "godot_console"):
        found = shutil.which(name)
        if found:
            return Path(found)

    if os.name == "nt":
        for entry in os.environ.get("PATH", "").split(os.pathsep):
            if not entry:
                continue
            console_matches = [
                Path(match)
                for match in glob.glob(os.path.join(entry, "Godot*_console.exe"))
                if Path(match).is_file()
            ]
            if console_matches:
                console_matches.sort(
                    key=lambda p: _natural_sort_key(p.name), reverse=True
                )
                return console_matches[0]

    for name in ("godot4", "godot"):
        found = shutil.which(name)
        if found:
            return Path(found)

    return None


def classify_windows_godot_processes(
    processes: list[dict[str, object]], project_root: Path
) -> list[str]:
    target_norm = normalize_path_str(str(project_root))
    conflicts: list[str] = []

    for proc in processes:
        pid = proc.get("ProcessId")
        name = str(proc.get("Name") or "")
        cmdline = str(proc.get("CommandLine") or "")
        lower_name = name.lower()
        lower_cmd = cmdline.lower()

        if not GODOT_EDITOR_NAME_RE.match(name):
            continue
        if "godot-ai" in lower_name or "godot_ai" in lower_name:
            continue
        if "--headless" in lower_cmd or "--script" in lower_cmd:
            continue
        if "_console.exe" in lower_name and "--editor" not in lower_cmd:
            continue

        if not cmdline.strip():
            conflicts.append(
                f"PID {pid} ({name}): command line unavailable (cannot rule out target project)."
            )
            continue

        norm_cmd = normalize_path_str(cmdline)
        if target_norm in norm_cmd:
            conflicts.append(f"PID {pid} ({name}): {cmdline}")
            continue

        has_explicit_other_path = (
            "--path" in lower_cmd or "project.godot" in lower_cmd
        )
        if not has_explicit_other_path:
            conflicts.append(
                f"PID {pid} ({name}): no explicit project path in command line ({cmdline})."
            )
    return conflicts


def find_conflicting_godot_editors(project_root: Path) -> list[str]:
    """Detect Godot editor processes that may hold locks on project_root.

    Returns descriptions of processes that either target project_root or have
    an indeterminate target (safe-side block when host processes cannot be read).
    """
    target_norm = normalize_path_str(str(project_root))
    conflicts: list[str] = []

    if os.name == "nt":
        ps_cmd = (
            "Get-CimInstance Win32_Process | "
            "Where-Object { $_.Name -match 'godot' } | "
            "Select-Object ProcessId, Name, CommandLine | "
            "ConvertTo-Json -Compress"
        )
        completed = subprocess.run(
            ["powershell", "-NoProfile", "-Command", ps_cmd],
            capture_output=True,
            text=True,
            check=False,
        )
        if completed.returncode != 0:
            return [
                "Could not inspect host Godot processes via PowerShell "
                f"(exit={completed.returncode}); run --import outside a restricted sandbox."
            ]
        raw = completed.stdout.strip()
        if not raw:
            return []
        try:
            data = json.loads(raw)
        except json.JSONDecodeError:
            return ["Could not parse running Godot process list."]
        processes = data if isinstance(data, list) else [data]
        return classify_windows_godot_processes(processes, project_root)

    completed = subprocess.run(
        ["ps", "-eo", "pid=,args="],
        capture_output=True,
        text=True,
        check=False,
    )
    if completed.returncode != 0:
        return []
    for line in completed.stdout.splitlines():
        lower_line = line.lower()
        if "godot" not in lower_line:
            continue
        if "godot-ai" in lower_line or "godot_ai" in lower_line:
            continue
        if "--headless" in lower_line or "--script" in lower_line:
            continue
        if target_norm in normalize_path_str(line) or (
            "--path" not in lower_line and "project.godot" not in lower_line
        ):
            conflicts.append(line.strip())
    return conflicts


def _count_bracket_delta(text: str) -> int:
    delta = 0
    in_string = False
    escaped = False
    for ch in text:
        if escaped:
            escaped = False
            continue
        if in_string:
            if ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            continue
        if ch == '"':
            in_string = True
        elif ch in "{[(":
            delta += 1
        elif ch in "}])":
            delta -= 1
    return delta


def parse_project_godot(project_godot_path: Path) -> dict[str, dict[str, str]]:
    """Parse single-line key=value entries by section, skipping multiline blocks."""
    sections: dict[str, dict[str, str]] = {}
    current_section = ""
    bracket_depth = 0

    for raw_line in project_godot_path.read_text(encoding="utf-8").splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith(";"):
            continue
        if bracket_depth > 0:
            bracket_depth += _count_bracket_delta(stripped)
            if bracket_depth < 0:
                bracket_depth = 0
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            current_section = stripped[1:-1].strip()
            sections.setdefault(current_section, {})
            continue
        if "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        key = key.strip()
        value = value.strip()
        open_diff = _count_bracket_delta(value)
        if open_diff > 0:
            bracket_depth = open_diff
            continue
        sections.setdefault(current_section, {})[key] = value

    return sections


def unquote_godot_string(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        return value[1:-1]
    return value


def check_project_godot(project_root: Path) -> tuple[list[str], list[str]]:
    """Check project.godot main_scene, autoloads, and enabled plugins.

    Returns (errors, uid_references_to_verify_in_godot).
    """
    errors: list[str] = []
    uid_refs: list[str] = []

    project_godot = project_root / "project.godot"
    if not project_godot.is_file():
        return [f"project.godot not found at {project_godot}"], []

    sections = parse_project_godot(project_godot)

    def check_ref(label: str, raw_ref: str) -> None:
        ref = raw_ref.lstrip("*").strip()
        if not ref:
            errors.append(f"project.godot {label}: empty path")
            return
        if ref.startswith("uid://"):
            uid_refs.append(f"{label}={ref}")
            return
        if not ref.startswith("res://"):
            errors.append(f"project.godot {label}: unsupported path '{ref}'")
            return
        target = project_root / ref.removeprefix("res://")
        if not target.is_file():
            errors.append(f"project.godot {label}: missing file '{ref}'")

    main_scene_raw = sections.get("application", {}).get("run/main_scene")
    if main_scene_raw is not None:
        check_ref("application/run/main_scene", unquote_godot_string(main_scene_raw))

    for name, raw_val in sections.get("autoload", {}).items():
        check_ref(f"autoload/{name}", unquote_godot_string(raw_val))

    enabled_plugins_raw = sections.get("editor_plugins", {}).get("enabled")
    if enabled_plugins_raw:
        for item in PACKED_STRING_ITEM_RE.findall(enabled_plugins_raw):
            if item.startswith("res://"):
                check_ref("editor_plugins/enabled", item)

    return errors, uid_refs


def check_shader_includes(project_root: Path) -> tuple[int, list[str]]:
    shader_files = walk_project_files(project_root, SHADER_EXTENSIONS)
    errors: list[str] = []
    root_resolved = project_root.resolve()

    for shader_path in shader_files:
        text = shader_path.read_text(encoding="utf-8")
        cleaned = LINE_COMMENT_RE.sub("", BLOCK_COMMENT_RE.sub("", text))
        for match in SHADER_INCLUDE_RE.finditer(cleaned):
            inc = match.group(1).strip()
            if inc.startswith("res://"):
                target = (project_root / inc.removeprefix("res://")).resolve()
            else:
                target = (shader_path.parent / inc).resolve()

            rel_shader = to_res_path(shader_path, project_root)
            try:
                target.relative_to(root_resolved)
            except ValueError:
                errors.append(
                    f"{rel_shader}: #include escapes project root: \"{inc}\""
                )
                continue

            if not target.is_file():
                errors.append(
                    f"{rel_shader}: missing #include target: \"{inc}\""
                )

    return len(shader_files), errors


def is_excluded_res_path(res_path: str, project_root: Path) -> bool:
    if not res_path.startswith("res://"):
        return False
    rel = Path(res_path.removeprefix("res://"))
    current = project_root
    for part in rel.parts[:-1]:
        current = current / part
        if is_excluded_dir(current, project_root):
            return True
    return False


def extract_godot_warnings(
    stdout: str, stderr: str, project_root: Path
) -> list[str]:
    warnings: list[str] = []
    seen: set[str] = set()
    for stream in (stderr, stdout):
        lines = stream.splitlines()
        i = 0
        while i < len(lines):
            line = lines[i]
            if GODOT_WARNING_RE.search(line):
                entry = line.strip()
                gdscript_res_path: str | None = None
                at_detail: str | None = None
                j = i + 1
                while j < len(lines) and (
                    lines[j].startswith(" ") or lines[j].startswith("\t")
                ):
                    detail = lines[j].strip()
                    if detail.startswith("at:"):
                        match = GDSCRIPT_WARNING_AT_RE.match(detail)
                        if match:
                            gdscript_res_path = match.group(1)
                            at_detail = detail
                    j += 1
                if (
                    gdscript_res_path is not None
                    and not is_excluded_res_path(gdscript_res_path, project_root)
                ):
                    formatted = f"{entry} ({at_detail})"
                    if formatted not in seen:
                        seen.add(formatted)
                        warnings.append(formatted)
                elif RESOURCE_UID_WARNING_RE.search(entry):
                    res_match = RES_PATH_RE.search(entry)
                    if res_match is None or not is_excluded_res_path(
                        res_match.group(0), project_root
                    ):
                        if entry not in seen:
                            seen.add(entry)
                            warnings.append(entry)
                i = j
            else:
                i += 1
    return warnings


def extract_godot_errors(stdout: str, stderr: str) -> list[str]:
    error_lines: list[str] = []
    for stream in (stderr, stdout):
        lines = stream.splitlines()
        i = 0
        while i < len(lines):
            line = lines[i]
            if GODOT_ERROR_RE.search(line):
                entry = line.strip()
                j = i + 1
                while j < len(lines) and (
                    lines[j].startswith(" ") or lines[j].startswith("\t")
                ):
                    detail = lines[j].strip()
                    if detail.startswith("at:"):
                        entry = f"{entry} ({detail})"
                    j += 1
                error_lines.append(entry)
                i = j
            else:
                i += 1
    return error_lines


def run_godot_import(godot_bin: Path, project_root: Path) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="verify_godot_log_") as log_dir:
        log_file = Path(log_dir) / "godot_import.log"
        cmd = [
            str(godot_bin),
            "--headless",
            "--path",
            str(project_root),
            "--log-file",
            str(log_file),
            "--import",
        ]
        print("[verify] Running Godot --import...", flush=True)
        completed = subprocess.run(
            cmd,
            cwd=project_root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
    errors = extract_godot_errors(completed.stdout, completed.stderr)
    if completed.returncode != 0 and not errors:
        errors.append(f"Godot --import exited with code {completed.returncode}.")
    return errors


def run_godot_load_check(
    godot_bin: Path,
    project_root: Path,
    verify_script: Path,
    targets: list[Path],
    uid_refs: list[str],
) -> list[str]:
    if not verify_script.is_file():
        return [f"Verification script not found: {verify_script}"]

    res_paths = [to_res_path(p, project_root) for p in targets]
    with tempfile.TemporaryDirectory(prefix="verify_godot_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        targets_file = tmp_path / "targets.txt"
        log_file = tmp_path / "godot_verify.log"
        with targets_file.open("w", encoding="utf-8") as tmp:
            for path in res_paths:
                tmp.write(path + "\n")
            for ref in uid_refs:
                tmp.write(f"UID:{ref}\n")

        cmd = [
            str(godot_bin),
            "--headless",
            "--debug",
            "--ignore-error-breaks",
            "--path",
            str(project_root),
            "--log-file",
            str(log_file),
            "--script",
            str(verify_script),
            "--",
            f"--targets-file={targets_file}",
        ]
        print(
            f"[verify] Loading {len(res_paths)} resource(s) via headless Godot...",
            flush=True,
        )
        completed = subprocess.run(
            cmd,
            cwd=project_root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )

    errors = extract_godot_errors(completed.stdout, completed.stderr)
    warnings = extract_godot_warnings(
        completed.stdout, completed.stderr, project_root
    )
    errors.extend(warnings)
    marker = VERIFY_MARKER_RE.search(completed.stdout)
    if marker is None:
        errors.append(
            "verify_project.gd did not emit completion summary "
            f"(exit={completed.returncode})."
        )
    else:
        checked_count = int(marker.group(1))
        failed_count = int(marker.group(2))
        if checked_count != len(res_paths):
            errors.append(
                f"verify_project.gd checked {checked_count} resource(s), "
                f"expected {len(res_paths)}."
            )
        if failed_count > 0 and not errors:
            errors.append(f"verify_project.gd reported {failed_count} failure(s).")

    if completed.returncode != 0 and not errors:
        errors.append(
            f"Godot headless load check exited with code {completed.returncode}."
        )
    return errors


def run_automated_tests(project_root: Path) -> list[str]:
    """Hook for future automated tests (unused for now)."""
    _ = project_root
    return []


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Verify Godot project integrity."
    )
    parser.add_argument(
        "--import",
        dest="do_import",
        action="store_true",
        help="Run Godot --import before verification (non-editor fallback only).",
    )
    parser.add_argument(
        "--project",
        type=Path,
        default=None,
        help="Godot project root directory (defaults to parent of tools/).",
    )
    parser.add_argument(
        "--godot",
        type=str,
        default=None,
        help="Path or command name of Godot console executable.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    tools_dir = Path(__file__).resolve().parent
    project_root = (
        args.project.resolve()
        if args.project is not None
        else tools_dir.parent
    )

    if not (project_root / "project.godot").is_file():
        print(
            f"[verify] ERROR: project.godot not found in {project_root}",
            file=sys.stderr,
            flush=True,
        )
        return 1

    if args.do_import:
        conflicts = find_conflicting_godot_editors(project_root)
        if conflicts:
            print(
                "[verify] WARNING: Aborted --import because a Godot editor "
                "process may be open for this project:",
                file=sys.stderr,
                flush=True,
            )
            for item in conflicts:
                print(f"  - {item}", file=sys.stderr, flush=True)
            print(
                "[verify] Use Godot AI filesystem scan while the editor is "
                "open, or close the editor before running --import.",
                file=sys.stderr,
                flush=True,
            )
            return 1

    godot_bin = resolve_godot_bin(args.godot)
    if godot_bin is None:
        print(
            "[verify] ERROR: Godot console executable not found. "
            "Set GODOT_BIN, add Godot*_console.exe to PATH, or pass --godot.",
            file=sys.stderr,
            flush=True,
        )
        return 2

    all_errors: list[str] = []

    if args.do_import:
        import_errors = run_godot_import(godot_bin, project_root)
        all_errors.extend(f"[import] {e}" for e in import_errors)

    project_errors, uid_refs = check_project_godot(project_root)
    all_errors.extend(f"[project.godot] {e}" for e in project_errors)

    shader_count, shader_errors = check_shader_includes(project_root)
    print(f"[verify] Checked {shader_count} shader file(s) for #include paths.", flush=True)
    all_errors.extend(f"[shader] {e}" for e in shader_errors)

    load_targets = walk_project_files(project_root, LOAD_EXTENSIONS)
    load_errors = run_godot_load_check(
        godot_bin=godot_bin,
        project_root=project_root,
        verify_script=tools_dir / "verify_project.gd",
        targets=load_targets,
        uid_refs=uid_refs,
    )
    all_errors.extend(f"[load] {e}" for e in load_errors)

    test_errors = run_automated_tests(project_root)
    all_errors.extend(f"[test] {e}" for e in test_errors)

    if all_errors:
        print(
            f"[verify] FAILED with {len(all_errors)} error(s):",
            file=sys.stderr,
            flush=True,
        )
        for err in all_errors:
            print(f"  - {err}", file=sys.stderr, flush=True)
        return 1

    print(
        f"[verify] OK (loaded={len(load_targets)}, shaders={shader_count})",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
