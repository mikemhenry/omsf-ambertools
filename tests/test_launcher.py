from __future__ import annotations

import os
from pathlib import Path

import pytest

from ambertools._launcher import child_environment, command_path


def test_child_environment_overrides_amberhome(tmp_path: Path) -> None:
    (tmp_path / "bin").mkdir()
    env = child_environment(root=tmp_path, environ={"PATH": "/usr/bin", "AMBERHOME": "/wrong"})
    assert env["AMBERHOME"] == str(tmp_path)
    assert env["PATH"].split(os.pathsep)[0] == str(tmp_path / "bin")


def test_command_path_rejects_unknown_program(tmp_path: Path) -> None:
    with pytest.raises(ValueError):
        command_path("tleap", root=tmp_path)


def test_command_path_requires_executable(tmp_path: Path) -> None:
    binary = tmp_path / "bin" / "sqm"
    binary.parent.mkdir()
    binary.write_text("not executable")
    with pytest.raises(RuntimeError, match="not executable"):
        command_path("sqm", root=tmp_path)
