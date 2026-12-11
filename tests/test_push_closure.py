from __future__ import annotations

import ast
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SCOPES = ("src", "tests")


def _pushed_files() -> set[str]:
    listing = subprocess.run(
        ["git", "ls-files", "-co", "--exclude-standard", "--", *SCOPES, "pyproject.toml"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if listing.returncode != 0:
        pytest.skip("not a git checkout")
    return {name for name in listing.stdout.splitlines() if (ROOT / name).is_file()}


def _module_files(dotted: str) -> list[str]:
    base = "src/" + dotted.replace(".", "/")
    return [f"{base}.py", f"{base}/__init__.py"]


def _clew_imports(source: str) -> list[tuple[str, list[str]]]:
    imports: list[tuple[str, list[str]]] = []
    for node in ast.walk(ast.parse(source)):
        if isinstance(node, ast.Import):
            imports.extend((alias.name, []) for alias in node.names if alias.name.split(".")[0] == "clew")
        elif isinstance(node, ast.ImportFrom) and node.level == 0 and (node.module or "").split(".")[0] == "clew":
            imports.append((node.module, [alias.name for alias in node.names if alias.name != "*"]))
    return imports


def unshipped_imports(source: str, pushed: set[str], exists_on_disk=lambda candidate: False) -> list[str]:
    missing = []
    for module, names in _clew_imports(source):
        if not any(candidate in pushed for candidate in _module_files(module)):
            missing.append(module)
            continue
        for name in names:
            submodule = f"{module}.{name}"
            on_disk = any(exists_on_disk(candidate) for candidate in _module_files(submodule))
            if on_disk and not any(candidate in pushed for candidate in _module_files(submodule)):
                missing.append(submodule)
    return missing


class TestTheCheckerItself:
    PUSHED = frozenset({"src/clew/__init__.py", "src/clew/a.py", "src/clew/pkg/__init__.py", "src/clew/pkg/b.py"})

    def test_an_import_of_a_shipped_module_passes(self):
        assert unshipped_imports("from clew.a import thing", set(self.PUSHED)) == []
        assert unshipped_imports("import clew.pkg.b", set(self.PUSHED)) == []
        assert unshipped_imports("from clew.pkg import b", set(self.PUSHED)) == []

    def test_an_import_of_a_module_absent_from_the_shipped_set_is_reported(self):
        assert unshipped_imports("from clew.hidden import thing", set(self.PUSHED)) == ["clew.hidden"]

    def test_a_module_on_disk_but_not_shipped_is_reported_even_as_a_submodule_import(self):
        on_disk = {"src/clew/pkg/hidden.py"}
        found = unshipped_imports("from clew.pkg import hidden", set(self.PUSHED), on_disk.__contains__)
        assert found == ["clew.pkg.hidden"]

    def test_an_imported_attribute_of_a_shipped_module_is_not_mistaken_for_a_module(self):
        assert unshipped_imports("from clew.a import some_function", set(self.PUSHED)) == []

    def test_an_import_inside_a_function_is_seen(self):
        source = "def f():\n    from clew.hidden import thing\n"
        assert unshipped_imports(source, set(self.PUSHED)) == ["clew.hidden"]

    def test_third_party_and_stdlib_imports_are_ignored(self):
        assert unshipped_imports("import os\nfrom click import command\nimport numpy", set(self.PUSHED)) == []


class TestTheShippedTreeImportsOnlyWhatItShips:
    def test_every_clew_import_resolves_to_a_file_a_fresh_clone_would_have(self):
        pushed = _pushed_files()
        python_files = sorted(name for name in pushed if name.endswith(".py"))
        assert len(python_files) > 50, "the scan must see the whole tree, or finding nothing proves nothing"

        offenders: dict[str, list[str]] = {}
        scanned = 0
        for name in python_files:
            source = (ROOT / name).read_text()
            scanned += len(_clew_imports(source))
            missing = unshipped_imports(source, pushed, lambda candidate: (ROOT / candidate).is_file())
            if missing:
                offenders[name] = missing

        assert scanned > 100
        assert offenders == {}, (
            "these files import a module that exists locally but is git-excluded or absent, so a fresh "
            f"clone of the pushed tree cannot import them: {offenders}"
        )

    def test_the_default_engine_modules_are_in_the_shipped_set(self):
        pushed = _pushed_files()
        for module in (
            "clew.transcription.qwen_mlx_transcriber",
            "clew.transcription.qwen_mlx_worker",
            "clew.transcription.audio_io",
            "clew.transcription.engine_progress",
            "clew.pipeline",
        ):
            assert any(candidate in pushed for candidate in _module_files(module)), module
