"""Из корня пакета запустите python3 tools/test_trip.py (Windows — py -3 tools/test_trip.py).
Проверки используют временные файлы и подменяют запуск Cargo и примера.
"""

import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import check_trip as trip
else:
    import check_trip as trip


def artifact(path, kind="example"):
    return json.dumps({
        "reason": "compiler-artifact",
        "target": {"name": "party_trip", "kind": [kind]},
        "executable": str(path),
    })


FINISHED = '{"reason":"build-finished","success":true}'


class ПутьПримера(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.target = self.root / "Другая сборка"
        name = "party_trip.exe" if os.name == "nt" else "party_trip"
        self.binary = self.target / "примеры" / name
        self.binary.parent.mkdir(parents=True)
        self.binary.touch()

    def test_должен_брать_путь_из_сообщения_об_исполняемом_примере(self):
        rows = [artifact(self.binary, "bin"), artifact(self.binary), FINISHED]
        self.assertEqual(trip.find_example("\r\n".join(rows).encode(), self.target), self.binary)

    def test_не_должен_принимать_неоднозначный_путь(self):
        rows = [artifact(self.binary), artifact(self.binary), FINISHED]
        with self.assertRaises(ValueError):
            trip.find_example("\n".join(rows), self.target)

    def test_не_должен_брать_файл_вне_каталога_сборки(self):
        outside = self.root / self.binary.name
        outside.touch()
        with self.assertRaises(ValueError):
            trip.find_example(artifact(outside) + "\n" + FINISHED, self.target)

    def test_не_должен_запускать_командный_файл(self):
        script = self.binary.with_suffix(".cmd")
        script.touch()
        with self.assertRaises(ValueError):
            trip.find_example(artifact(script) + "\n" + FINISHED, self.target)

    def test_не_должен_принимать_отсутствующий_файл(self):
        missing = self.target / self.binary.name
        with self.assertRaises(ValueError):
            trip.find_example(artifact(missing) + "\n" + FINISHED, self.target)

    def test_не_должен_принимать_незавершённую_сборку(self):
        with self.assertRaises(ValueError):
            trip.find_example(artifact(self.binary), self.target)

    def test_не_должен_принимать_результат_неуспешной_сборки(self):
        failed = '{"reason":"build-finished","success":false}'
        with self.assertRaises(ValueError):
            trip.find_example(artifact(self.binary) + "\n" + failed, self.target)

    def test_не_должен_пропускать_повреждённое_сообщение(self):
        with self.assertRaises(ValueError):
            trip.find_example(artifact(self.binary) + "\n{\n" + FINISHED, self.target)


class РезультатЭтапа(unittest.TestCase):
    def reject(self, stdout, stderr=b"", code=0):
        result = subprocess.CompletedProcess([], code, stdout, stderr)
        with patch.object(subprocess, "run", return_value=result), self.assertRaises(ValueError):
            trip.step(Path("party_trip"), "outgoing", Path("start.glstudio"))

    def test_не_должен_принимать_пустой_ответ(self):
        self.reject(b"")

    def test_не_должен_принимать_пустой_ожидаемый_маркер(self):
        with patch.dict(trip.MARKERS, outgoing=b""):
            self.reject(b"\n")

    def test_не_должен_принимать_двойной_ответ(self):
        self.reject(b"GL_TRIP_OUTGOING_OK\n" * 2)

    def test_не_должен_принимать_ответ_другого_этапа(self):
        self.reject(b"GL_TRIP_RETURNING_OK\n")

    def test_не_должен_принимать_маркер_с_ошибкой(self):
        self.reject(b"GL_TRIP_OUTGOING_OK\n", stderr=b"error")

    def test_не_должен_принимать_маркер_при_сбое_процесса(self):
        self.reject(b"GL_TRIP_OUTGOING_OK\n", code=1)

    def test_должен_останавливаться_по_таймауту(self):
        with patch.object(subprocess, "run", side_effect=subprocess.TimeoutExpired([], 30)):
            with self.assertRaisesRegex(ValueError, "время ожидания"):
                trip.step(Path("party_trip"), "outgoing", Path("start.glstudio"))

    def test_не_должен_принимать_путь_от_пользователя(self):
        with patch.object(trip.sys, "argv", ["check_trip.py", "sample"]), patch.object(trip, "build") as build:
            with self.assertRaises(ValueError):
                trip.main()
            build.assert_not_called()


class ЦелостностьПереноса(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.calls = []
        self.change = lambda stage, source, output: None

    def process(self, args, *, cwd, timeout, shell, env, **kwargs):
        self.assertFalse(shell)
        self.assertGreater(timeout, 0)
        self.assertEqual(env["HOME"], str(cwd))
        binary, stage, source, *extra = args
        self.assertEqual(source.parent, cwd)
        self.calls.append((stage, cwd))
        if stage == "outgoing":
            source.write_bytes(b"start")
            output = None
        else:
            output, = extra
            self.assertEqual(output.parent, cwd)
            self.assertEqual(source.read_bytes(), b"start")
            if stage == "stopover":
                output.write_bytes(b"back")
            else:
                self.assertEqual(stage, "returning")
                self.assertEqual(output.read_bytes(), b"back")
        self.change(stage, source, output)
        marker = f"GL_TRIP_{stage.upper()}_OK\r\n".encode()
        return subprocess.CompletedProcess(args, 0, marker, b"")

    def execute(self):
        stream = io.StringIO()
        with (patch.object(trip.sys, "argv", ["check_trip.py"]),
              patch.object(trip, "build", return_value=self.root / "party_trip"),
              patch.object(subprocess, "run", side_effect=self.process),
              contextlib.redirect_stdout(stream)):
            trip.main()
        return stream.getvalue().splitlines()

    def test_должен_подтвердить_два_независимых_прогона_один_раз(self):
        lines = self.execute()
        self.assertEqual(lines.count("GL_TRIP_OK"), 1)
        self.assertTrue(any("одном компьютере" in line for line in lines))
        self.assertEqual([stage for stage, _ in self.calls],
                         ["outgoing", "stopover", "returning", "returning"] * 2)
        self.assertEqual(len({folder for _, folder in self.calls}), 4)

    def test_должен_отклонять_расхождение_двух_прогонов(self):
        results = [(b"start", b"back"), (b"start", b"edit")]
        with patch.object(trip, "trip", side_effect=results):
            with self.assertRaisesRegex(ValueError, "Повторный перенос"):
                self.execute()

    def test_должен_заметить_изменение_копии_при_передаче(self):
        def change(stage, source, output):
            if stage == "stopover":
                source.write_bytes(b"other")

        self.change = change
        with self.assertRaisesRegex(ValueError, "stopover"):
            self.execute()

    def test_должен_заметить_изменение_исходника_при_повторном_чтении(self):
        def change(stage, source, output):
            if len(self.calls) == 4:
                source.write_bytes(b"other")

        self.change = change
        with self.assertRaisesRegex(ValueError, "returning"):
            self.execute()

    def test_должен_заметить_изменение_промежуточного_экспорта(self):
        def change(stage, source, output):
            if stage == "returning":
                (self.calls[1][1] / output.name).write_bytes(b"edit")

        self.change = change
        with self.assertRaisesRegex(ValueError, "returning"):
            self.execute()

    def test_должен_заметить_изменение_возвращённой_копии(self):
        def change(stage, source, output):
            if stage == "returning":
                output.write_bytes(b"edit")

        self.change = change
        with self.assertRaisesRegex(ValueError, "returning"):
            self.execute()

    def test_не_должен_принимать_пустой_экспорт(self):
        path = self.root / "back.glparty"
        path.touch()
        with self.assertRaises(ValueError):
            trip.snapshot(path)

    def test_не_должен_заменять_занятый_файл(self):
        path = self.root / "start.glstudio"
        path.write_bytes(b"old")
        with self.assertRaises(FileExistsError):
            trip.deliver(trip.Snapshot(0, 0, b"new"), path)
        self.assertEqual(path.read_bytes(), b"old")


if __name__ == "__main__":
    unittest.main()
