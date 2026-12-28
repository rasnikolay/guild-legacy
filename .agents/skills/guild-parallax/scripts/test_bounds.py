import unittest

from bounds import margins


class ЗапасСлоя(unittest.TestCase):
    def test_должен_учитывать_смещённую_опору(self):
        left, right = margins(-240, 1488, 1280, 842, 0.8, 0)
        self.assertAlmostEqual(left, 23.6)
        self.assertAlmostEqual(right, 78.8)

    def test_должен_применять_ход_после_масштаба(self):
        self.assertEqual(margins(0, 1280, 1280, 854, 1.25, 20, 1.5, 2), (181.5, 74.5))

    def test_должен_обнаруживать_нехватку_на_одном_краю(self):
        self.assertEqual(margins(-100, 720, 720, 412, 1, 1), (99, -1))

    def test_должен_принимать_нулевой_ход_при_точном_покрытии(self):
        self.assertEqual(margins(0, 1280, 1280, 854, 1, 0), (0, 0))

    def test_не_должен_сдвигать_неподвижный_план(self):
        self.assertEqual(margins(0, 1280, 1280, 854, 1, 100, 0), (0, 0))

    def test_должен_отклонять_недопустимую_геометрию(self):
        for args in [(0, 0, 1, 0, 1, 0), (0, 1, 1, 0, 0, 0), (0, 1, 1, 0, 1, -1),
                     (0, 1, 1, 0, float("nan"), 0), (0, 1, 1, 0, 1, 0, float("inf"))]:
            with self.subTest(args=args), self.assertRaises(ValueError):
                margins(*args)
