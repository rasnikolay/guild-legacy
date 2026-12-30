"""Проверки привязки и запуска на временных файлах, без компилятора и Godot."""
import json
from pathlib import Path
import tempfile
import tomllib
import unittest

import bind_basis
import check_workshop


class Привязка(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        tree = Path(temp.name).resolve()
        self.adapter = tree / "Стенд/связь/Cargo.toml"
        self.adapter.parent.mkdir(parents=True)
        self.root = tree / "Основа и тесты"
        self.root.mkdir()
        (self.root / "Cargo.toml").write_text(
            '[workspace.package]\nrust-version="1.100"\n', encoding="utf-8"
        )
        lines = ['[package]', 'name="guild-studio"', '[dependencies]']
        for name in bind_basis.CRATES:
            package = self.root / "crates" / name.removeprefix("guild-")
            (package / "src").mkdir(parents=True)
            (package / "src/lib.rs").touch()
            (package / "Cargo.toml").write_text(f'[package]\nname="{name}"\n', encoding="utf-8")
            lines.append(f'{name} = {{ path = "../old/{name}" }} # Локально')
        lines.append('serde = "1"')
        self.original = "\r\n".join(lines).encode()
        self.adapter.write_bytes(self.original)

    def test_проверка_без_записи_не_должна_изменять_манифест(self):
        with self.assertRaisesRegex(ValueError, "--write"):
            bind_basis.bind(self.adapter, self.root)
        self.assertEqual(self.original, self.adapter.read_bytes())

    def test_привязка_должна_сохранить_пути_с_пробелом_и_другие_настройки(self):
        self.assertTrue(bind_basis.bind(self.adapter, self.root, write=True))
        self.assertFalse(bind_basis.bind(self.adapter, self.root))
        result = self.adapter.read_bytes()
        self.assertEqual(result.count(b"\r\n"), self.original.count(b"\r\n"))
        self.assertEqual(result.count("# Локально".encode()), 3)
        deps = tomllib.loads(result.decode("utf-8"))["dependencies"]
        self.assertEqual(deps["serde"], "1")
        for name in bind_basis.CRATES:
            self.assertEqual((self.adapter.parent / deps[name]["path"]).resolve(),
                             self.root / "crates" / name.removeprefix("guild-"))

    def test_отсутствие_одного_пакета_не_должно_частично_обновлять_пути(self):
        (self.root / "crates/profiles/src/lib.rs").unlink()
        with self.assertRaisesRegex(ValueError, "guild-profiles"):
            bind_basis.bind(self.adapter, self.root, write=True)
        self.assertEqual(self.original, self.adapter.read_bytes())

    def test_привязка_не_должна_удалять_параметры_зависимости(self):
        path = self.adapter
        original = self.original.replace(b'core" }', b'core", optional = true }')
        path.write_bytes(original)
        with self.assertRaisesRegex(ValueError, "guild-core"):
            bind_basis.bind(path, self.root, write=True)
        self.assertEqual(original, path.read_bytes())


class ПовторКомплекта(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.client = self.root / "client"
        (self.client / ".godot").mkdir(parents=True)
        self.lib = self.client / "native/bin/test.dll"
        self.lib.parent.mkdir(parents=True)
        self.lib.write_bytes(b"first")
        self.script = self.client / "test.gd"
        self.script.write_text("before")
        adapter = self.root / "adapter"
        adapter.mkdir()
        (adapter / "Cargo.toml").write_text('[dependencies]\nguild-systems = { path = ".." }')
        self.source = self.root / "src/lib.rs"
        self.source.parent.mkdir()
        self.source.write_text("before")

    def prepare(self):
        w = check_workshop
        artifact = w.NativeArtifact(self.lib, w.platform.machine(), "debug",
                                    frozenset(["engine", "default", "prototypes"]),
                                    w.digest(self.lib), w.sources(self.client))
        w.remember(self.client, artifact, w.native_inputs(self.root))

    def status(self):
        return check_workshop.reuse_status(self.root, self.client, self.lib.name)

    def test_повтор_должен_отличить_старую_библиотеку_от_новой_подготовки(self):
        self.assertEqual(self.status(), "UNVERIFIED")
        self.prepare()
        self.assertEqual(self.status(), "INPUTS_MATCH")
        self.source.write_text("after")
        self.assertEqual(self.status(), "RUST_CHANGED")
        self.lib.write_bytes(b"second")
        self.assertEqual(self.status(), "LIBRARY_CHANGED")
        self.prepare()
        self.assertEqual(self.status(), "INPUTS_MATCH")

    def test_изменение_сценария_должно_отличаться_от_изменения_библиотеки(self):
        self.prepare()
        self.script.write_text("changed")
        self.assertEqual(self.status(), "CLIENT_CHANGED")

    def test_повреждённая_метка_не_должна_подтверждать_сборку(self):
        self.prepare()
        (self.client / ".godot/workshop.json").write_text("{")
        self.assertEqual(self.status(), "UNVERIFIED")


class ВыборочнаяПроверка(unittest.TestCase):
    def test_реестр_должен_сохранить_другие_расширения_и_не_повторять_регистрацию(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / ".godot").mkdir()
            registry = root / ".godot/extension_list.cfg"
            other = "res://another.gdextension"
            registry.write_text(other, encoding="utf-8")
            check_workshop.register(root)
            check_workshop.register(root)
            self.assertEqual(registry.read_text(encoding="utf-8").splitlines(),
                             [other, check_workshop.EXTENSION])

    def test_библиотеку_нужно_брать_из_текущей_сборки(self):
        with tempfile.TemporaryDirectory() as folder:
            for name in ["guild_studio.dll", "libguild_studio.dylib"]:
                with self.subTest(name=name):
                    image = Path(folder) / name
                    image.touch()
                    info = {"reason": "compiler-artifact",
                            "target": {"name": "guild_studio", "crate_types": ["cdylib", "rlib"]},
                            "filenames": [str(image), str(image.with_suffix(".rlib"))]}
                    row = json.dumps(info)
                    self.assertEqual(check_workshop.find_image(row, name), image)

    def test_ошибка_движка_должна_отменять_успешный_маркер(self):
        with self.assertRaisesRegex(ValueError, "Godot"):
            check_workshop.verify_output("SCRIPT ERROR: bad call\nGL_EXAMPLE_OK", "GL_EXAMPLE_OK")

    def test_досрочный_выход_не_должен_означать_успех(self):
        with self.assertRaisesRegex(ValueError, "GL_EXAMPLE_OK"):
            check_workshop.verify_output("Godot Engine", "GL_EXAMPLE_OK")

    def test_двойной_ответ_не_должен_означать_успех(self):
        with self.assertRaisesRegex(ValueError, "GL_EXAMPLE_OK"):
            check_workshop.verify_output("GL_EXAMPLE_OK\nGL_EXAMPLE_OK", "GL_EXAMPLE_OK")


if __name__ == "__main__":
    unittest.main()
