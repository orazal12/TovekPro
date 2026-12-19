import pathlib
import tempfile
import unittest
from unittest import mock

import accuracy_check


class NormalizeTests(unittest.TestCase):
    def test_strips_path_and_line(self):
        self.assertEqual(
            accuracy_check.normalize(r"C:\x\y\a.luau:12:3: boom"),
            "FILE: boom",
        )

    def test_strips_bare_filename(self):
        self.assertEqual(accuracy_check.normalize("a.dec.luau: boom"), "FILE: boom")

    def test_leaves_other_text(self):
        self.assertEqual(accuracy_check.normalize("hello 42\n"), "hello 42\n")


class FindToolTests(unittest.TestCase):
    def test_explicit_wins_over_env(self):
        with mock.patch.dict("os.environ", {"LUAU_EXE": r"C:\env\luau.exe"}):
            found = accuracy_check.find_tool(r"C:\exp\luau.exe", "LUAU_EXE", [])
        self.assertEqual(found, pathlib.Path(r"C:\exp\luau.exe").resolve())

    def test_env_wins_over_candidates(self):
        with mock.patch.dict("os.environ", {"LUAU_EXE": r"C:\env\luau.exe"}):
            found = accuracy_check.find_tool(None, "LUAU_EXE", [])
        self.assertEqual(found, pathlib.Path(r"C:\env\luau.exe").resolve())

    def test_first_existing_candidate(self):
        with tempfile.TemporaryDirectory() as td:
            td = pathlib.Path(td)
            hit = td / "tool.exe"
            hit.write_bytes(b"x")
            found = accuracy_check.find_tool(None, "NO_SUCH_ENV_VAR_X", [td / "missing.exe", hit])
        self.assertEqual(found, hit.resolve())

    def test_none_when_missing(self):
        self.assertIsNone(
            accuracy_check.find_tool(None, "NO_SUCH_ENV_VAR_X", [pathlib.Path("definitely-missing-xyz")])
        )


class ExpectedFailureTests(unittest.TestCase):
    def _fixture(self, td, expect_text=None):
        source = pathlib.Path(td) / "f.luau"
        source.write_text("print(1)\n", encoding="utf-8")
        if expect_text is not None:
            source.with_suffix(".expect").write_text(expect_text, encoding="utf-8")
        return source

    def test_valid_token(self):
        with tempfile.TemporaryDirectory() as td:
            self.assertEqual(accuracy_check.expected_failure(self._fixture(td, "mismatch\n")), "mismatch")

    def test_unknown_token_is_none(self):
        with tempfile.TemporaryDirectory() as td:
            self.assertIsNone(accuracy_check.expected_failure(self._fixture(td, "bogus")))

    def test_no_sidecar_is_none(self):
        with tempfile.TemporaryDirectory() as td:
            self.assertIsNone(accuracy_check.expected_failure(self._fixture(td)))


if __name__ == "__main__":
    unittest.main()
