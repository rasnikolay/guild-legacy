"""Проверка происхождения и одновременного доступа без сборки и экспорта."""
import json
from pathlib import Path
import struct
import tempfile
import unittest

from native_build import (NativeArtifact, cargo_source, check_dependencies, check_resources,
                          client_lock, digest, executable_digest, sources)


class Комплект(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.client = self.root / "client"
        self.client.mkdir()
        (self.client / "export_presets.cfg").write_text(
            ''.join(f'[preset.{i}]\nname="{name}"\nexport_filter="all_resources"\n'
                    'exclude_filter="verification/*"\n'
                    for i, name in enumerate(("macOS", "Windows Desktop"))))
        self.script = self.client / "root.gd"
        self.script.write_text('const Child = preload("child.gd")')
        self.resource = self.client / "child.svg"
        self.resource.write_text("<svg/>")
        self.import_file = self.client / "child.svg.import"
        self.pair = 'importer="texture"\nsource_file="res://child.svg"\n'
        self.image = self.root / "release/test.dll"
        self.image.parent.mkdir()
        self.image.write_bytes(b"first")
        self.artifact = NativeArtifact(self.image, "x86_64", "release",
                                       frozenset({"default", "engine"}), digest(self.image), sources(self.client))

    def cargo(self, **changes):
        row = dict(reason="compiler-artifact", target=dict(name="guild_studio", crate_types=["cdylib"]),
                   filenames=[str(self.image)], manifest_path=str(self.root / "adapter/Cargo.toml"),
                   profile=dict(test=False, opt_level="3"), features=["default", "engine"])
        messages = json.dumps(row | changes) + '\n{"reason":"build-finished","success":true}'
        return cargo_source(messages, self.root, self.image.name, True)

    def test_проверка_должна_принимать_ровно_запрошенную_цель(self):
        self.assertEqual(self.cargo()[0], self.image)

    def test_чужой_манифест_должен_остановить_установку(self):
        with self.assertRaises(ValueError):
            self.cargo(manifest_path=str(self.root / "Cargo.toml"))

    def test_стенд_не_должен_выдаваться_за_продукт(self):
        with self.assertRaises(ValueError):
            self.cargo(features=["default", "engine", "prototypes"])

    def test_тестовый_профиль_не_должен_попадать_в_продукт(self):
        with self.assertRaises(ValueError):
            self.cargo(profile={"test": True, "opt_level": "3"})

    def test_параллельная_подготовка_того_же_клиента_не_должна_начаться(self):
        with client_lock(self.client):
            with self.assertRaises(ValueError), client_lock(self.client):
                self.fail()
        with client_lock(self.client):
            self.artifact.verify(self.client)

    def test_пропуск_относительной_ссылки_должен_остановить_выдачу(self):
        with self.assertRaises(ValueError):
            check_resources(self.client, sources(self.client))
        (self.client / "child.gd").touch()
        check_resources(self.client, sources(self.client))

    def test_замена_библиотеки_должна_остановить_выдачу(self):
        self.image.write_bytes(b"other")
        with self.assertRaises(ValueError):
            self.artifact.verify(self.client)

    def test_смена_ресурса_должна_остановить_выдачу(self):
        self.script.write_text("changed")
        with self.assertRaises(ValueError):
            self.artifact.verify(self.client)

    def test_новый_ресурс_должен_менять_снимок(self):
        (self.client / "untracked.gd").touch()
        with self.assertRaises(ValueError):
            self.artifact.verify(self.client)

    def test_первый_импорт_должен_зафиксировать_новые_настройки(self):
        self.import_file.write_text(self.pair)
        prepared = self.artifact.after_import(self.client)
        prepared.verify(self.client)
        self.import_file.write_text(self.pair + "changed")
        with self.assertRaises(ValueError):
            prepared.verify(self.client)

    def test_импорт_не_должен_заменять_прежние_настройки(self):
        self.import_file.write_text(self.pair)
        prepared = self.artifact.after_import(self.client)
        self.import_file.write_text(self.pair + "changed")
        with self.assertRaises(ValueError):
            prepared.after_import(self.client)

    def test_импорт_не_должен_принимать_другую_ссылку(self):
        self.import_file.write_text(self.pair.replace("child.svg", "other.svg"))
        with self.assertRaises(ValueError):
            self.artifact.after_import(self.client)

    def test_импорт_не_должен_принимать_файл_без_исходника(self):
        (self.client / "other.svg.import").write_text(self.pair.replace("child.svg", "other.svg"))
        with self.assertRaises(ValueError):
            self.artifact.after_import(self.client)

    def test_импорт_не_должен_менять_исходник(self):
        self.import_file.write_text(self.pair)
        self.resource.write_text("changed")
        with self.assertRaises(ValueError):
            self.artifact.after_import(self.client)

    def test_импорт_не_должен_добавлять_скрипты(self):
        (self.client / "new.gd").touch()
        with self.assertRaises(ValueError):
            self.artifact.after_import(self.client)

    def test_импорт_не_должен_заменять_библиотеку(self):
        self.image.write_bytes(b"other")
        with self.assertRaises(ValueError):
            self.artifact.after_import(self.client)

    def test_ядро_не_должно_получить_движок_через_переименование(self):
        (self.root / "Cargo.toml").write_text(
            '[package]\nname="guild-systems"\n[dependencies]\nother={package="godot",version="*"}\n')
        with self.assertRaisesRegex(ValueError, "godot"):
            check_dependencies(self.root)

    def test_смена_подписи_не_должна_скрывать_изменение_кода(self):
        def signed(code, signature):
            data = bytearray(128)
            struct.pack_into("<II", data, 0, 0xfeedfacf, 0x100000c)
            struct.pack_into("<II", data, 16, 2, 88)
            struct.pack_into("<II16s", data, 32, 0x19, 72, b"__LINKEDIT")
            struct.pack_into("<QQ", data, 72, 124, 4 + len(signature))
            struct.pack_into("<IIII", data, 104, 0x1d, 16, 128, len(signature))
            data[120] = code
            self.image.write_bytes(data + signature)
            return executable_digest(self.image)
        expected = signed(1, b"first")
        self.assertEqual(expected, signed(1, b"second"))
        self.assertNotEqual(expected, signed(2, b"second"))
