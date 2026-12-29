"""Изолированная проверка кандидата Windows без запуска Godot, Cargo и игры."""

import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import call, patch
import zipfile

import export_windows as windows
from native_build import NativeArtifact, digest, sources


def image(*, dll=False, machine=0x8664):
    # Минимальные заголовки с одной секцией, без исполняемого кода.
    data = bytearray(512)
    data[:2] = b"MZ"
    struct.pack_into("<I", data, 60, 128)
    flags = 0x2002 if dll else 0x0002
    struct.pack_into("<4sHH12xHHH", data, 128, b"PE\0\0", machine, 1, 240, flags, 0x20B)
    return data


def write_export(folder):
    (folder / windows.EXE).write_bytes(image())
    (folder / windows.DLL).write_bytes(image(dll=True))
    (folder / windows.PCK).write_bytes(b"resources")


class Стенд(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.client = self.root / "client"
        self.client.mkdir()
        self.output = self.root / "Новая сборка"
        self.enterContext(patch.object(windows, "CLIENT", self.client))
        self.enterContext(patch.object(windows, "ROOT", self.root))


class Каталог(Стенд):
    def test_путь_должен_быть_абсолютным(self):
        with self.assertRaisesRegex(ValueError, "абсолютный"):
            windows.check_destination(Path("relative"))

    def test_экспорт_не_должен_писать_в_client(self):
        with self.assertRaisesRegex(ValueError, "вне client"):
            windows.check_destination(self.root / "other" / ".." / "client" / "build")
        self.assertFalse((self.client / "build").exists())

    def test_экспорт_не_должен_идти_по_ссылке_в_client(self):
        link = self.root / "alias"
        try:
            link.symlink_to(self.client, target_is_directory=True)
        except OSError:
            self.skipTest("Нет прав на создание ссылки")
        with self.assertRaisesRegex(ValueError, "вне client"):
            windows.check_destination(link / "build")

    def test_каталог_не_должен_переиспользоваться(self):
        self.output.mkdir()
        with self.assertRaisesRegex(ValueError, "новая папка"):
            windows.check_destination(self.output)


class Сборка(Стенд):
    def setUp(self):
        super().setUp()
        self.manifest = self.root / "adapter/Cargo.toml"
        self.manifest.parent.mkdir()
        self.manifest.write_text('[features]\ndefault=[]\nengine=["dep:godot"]\n')
        self.extension = self.client / "native/studio.gdextension"
        self.extension.parent.mkdir()
        self.extension.write_text('[libraries]\nwindows.x86_64="res://native/bin/guild_studio.dll"\n')
        self.preset = self.client / "export_presets.cfg"
        self.preset.write_text(
            '[preset.1]\nname="Windows Desktop"\nplatform="Windows Desktop"\n'
            '[preset.1.options]\nbinary_format/architecture="x86_64"\ncodesign/enable=false\n'
        )
        self.run = self.enterContext(patch.object(windows, "run"))
        self.build = self.enterContext(patch.object(windows, "build_native"))

    def test_экспорт_не_должен_запускать_команды_на_mac(self):
        with patch("sys.platform", "darwin"), self.assertRaisesRegex(ValueError, "Windows x64"):
            windows.export(self.output)
        self.run.assert_not_called()
        self.build.assert_not_called()
        self.assertFalse(self.output.exists())

    def test_экспорт_не_должен_работать_на_windows_arm64(self):
        with patch("sys.platform", "win32"), patch("platform.machine", return_value="ARM64"):
            with self.assertRaisesRegex(ValueError, "Windows x64"):
                windows.export(self.output)

    def test_расширение_должно_ссылаться_на_результат_сборки(self):
        self.extension.write_text('[libraries]\nwindows.x86_64="res://other.dll"\n')
        with self.assertRaisesRegex(ValueError, "studio.gdextension"):
            windows.check_settings()

    def test_профиль_не_должен_включать_подпись(self):
        self.preset.write_text(self.preset.read_text().replace("false", "true"))
        with self.assertRaisesRegex(ValueError, "подписью"):
            windows.check_settings()

    def test_сборка_не_должна_включать_prototypes_по_умолчанию(self):
        self.manifest.write_text('[features]\ndefault=["prototypes"]\nengine=["dep:godot"]\n')
        with self.assertRaisesRegex(ValueError, "prototypes"):
            windows.check_settings()

    def test_другая_версия_движка_должна_остановить_сборку(self):
        self.run.return_value = "4.80.stable"
        with patch.object(windows, "check_host"), self.assertRaisesRegex(ValueError, "4.8"):
            windows.export(self.output)
        self.build.assert_not_called()

    def build_release(self, *, studio):
        self.assertTrue(studio)
        native = self.client / "native/bin"
        native.mkdir()
        library = native / windows.DLL
        library.write_bytes(image(dll=True))
        return NativeArtifact(library, "x86_64", "release", frozenset({"default","engine"}),
                              digest(library), sources(self.client))

    def test_импорт_не_должен_загружать_библиотеку_другой_архитектуры(self):
        self.run.return_value = "4.8.stable"
        native = self.client / "native/bin"
        native.mkdir()
        (native / windows.DLL).write_bytes(image(dll=True, machine=0xAA64))
        with patch.object(windows, "check_host"), self.assertRaisesRegex(ValueError, "x64"):
            windows.export(self.output)
        self.run.assert_called_once()

    def test_ошибка_импорта_должна_отменить_экспорт(self):
        self.build.side_effect = self.build_release
        self.run.side_effect = ["4.8.stable", "ERROR: import"]
        with patch.object(windows, "check_host"), self.assertRaisesRegex(ValueError, "Godot"):
            windows.export(self.output)
        self.assertEqual(self.run.call_count, 2)

    def test_экспорт_должен_использовать_release_и_профиль_windows_desktop(self):
        self.build.side_effect = self.build_release
        folder = self.output / windows.NAME
        godot = "Godot Console.exe"

        def run(args, timeout):
            if "--version" in args:
                return "4.8.stable"
            if "--export-release" in args:
                write_export(folder)
            return ""

        self.run.side_effect = run
        with patch.object(windows, "check_host"), patch.dict("os.environ", GODOT=godot):
            windows.export(self.output)
        self.build.assert_called_once_with(studio=True)
        command = [godot, "--headless", "--path", self.client]
        self.assertEqual(self.run.call_args_list, [
            call([godot, "--headless", "--version"], timeout=15),
            call([*command, "--import"], timeout=300),
            call([*command, "--export-release", "Windows Desktop", folder / windows.EXE], timeout=300),
        ])


class Упаковка(Стенд):
    def setUp(self):
        super().setUp()
        self.folder = self.output / windows.NAME
        self.folder.mkdir(parents=True)
        write_export(self.folder)
        self.native = hashlib.sha256(image(dll=True)).hexdigest()

    def package(self):
        return windows.package_release(self.folder, self.native, "4.8.stable")

    def test_приложение_должно_быть_x64(self):
        (self.folder / windows.EXE).write_bytes(image(machine=0x14C))
        with self.assertRaisesRegex(ValueError, "x64"):
            self.package()

    def test_библиотека_должна_быть_x64(self):
        (self.folder / windows.DLL).write_bytes(image(dll=True, machine=0xAA64))
        with self.assertRaisesRegex(ValueError, "x64"):
            self.package()

    def test_приложение_не_должно_заменять_dll(self):
        (self.folder / windows.DLL).write_bytes(image())
        with self.assertRaisesRegex(ValueError, "тип"):
            self.package()

    def test_неполный_заголовок_должен_остановить_упаковку(self):
        (self.folder / windows.EXE).write_bytes(image()[:160])
        with self.assertRaisesRegex(ValueError, "неполный"):
            self.package()

    def test_библиотека_должна_быть_рядом_с_приложением(self):
        nested = self.folder / "native/bin"
        nested.mkdir(parents=True)
        (self.folder / windows.DLL).rename(nested / windows.DLL)
        with self.assertRaisesRegex(ValueError, "в одной папке"):
            self.package()

    def test_посторонний_файл_должен_остановить_упаковку(self):
        (self.folder / "extra.txt").touch()
        with self.assertRaisesRegex(ValueError, "только"):
            self.package()

    def test_чужая_dll_не_должна_попасть_в_архив(self):
        (self.folder / windows.DLL).write_bytes(image(dll=True) + b"old")
        with self.assertRaisesRegex(ValueError, "отличается"):
            self.package()

    def test_pck_не_должен_быть_пустым(self):
        (self.folder / windows.PCK).write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "Пустой PCK"):
            self.package()

    def test_архив_должен_сохранить_пути_и_содержимое_файлов(self):
        with zipfile.ZipFile(self.package()) as package:
            expected = {p.relative_to(self.output).as_posix(): p.read_bytes()
                        for p in self.folder.iterdir()}
            self.assertCountEqual(package.namelist(), expected.keys())
            for name, data in expected.items():
                self.assertEqual(package.read(name), data)

    def test_отчёт_должен_указать_границы_проверки(self):
        report = self.package().with_suffix(".txt").read_text(encoding="utf-8")
        self.assertIn("не проверены", report)
        self.assertIn(self.native, report)

    def test_сумма_должна_соответствовать_готовому_zip(self):
        archive = self.package()
        checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
        self.assertEqual(archive.with_suffix(".zip.sha256").read_text(),
                         f"{checksum}  {archive.name}\n")

    def test_ошибка_проверки_не_должна_оставлять_готовый_zip(self):
        with patch.object(windows, "verify_zip", side_effect=ValueError("ZIP")):
            with self.assertRaisesRegex(ValueError, "ZIP"):
                self.package()
        self.assertFalse((self.output / windows.ARCHIVE).exists())

    def test_проверка_архива_должна_отклонять_лишний_путь(self):
        archive = self.output / "test.zip"
        with zipfile.ZipFile(archive, "w") as package:
            package.writestr("../extra", b"data")
        with self.assertRaisesRegex(ValueError, "состав"):
            windows.verify_zip(archive, {})

    def test_проверка_архива_должна_заметить_замену_данных(self):
        archive = self.output / "test.zip"
        with zipfile.ZipFile(archive, "w") as package:
            package.writestr(windows.DLL, b"changed")
        with self.assertRaisesRegex(ValueError, "изменился"):
            windows.verify_zip(archive, {windows.DLL: self.native})


if __name__ == "__main__":
    unittest.main()
