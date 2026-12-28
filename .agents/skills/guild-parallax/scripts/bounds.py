"""Проверка одной оси неповторяющегося слоя. Единицы — пиксели кадра."""

import argparse
from math import isfinite


def margins(start, end, size, pivot, scale, travel, response=1.0, guard=0.0):
    """Минимальные запасы у двух краёв при ходе камеры от −travel до +travel."""
    values = (start, end, size, pivot, scale, travel, response, guard)
    if not all(map(isfinite, values)) or end <= start or size <= 0 or scale <= 0:
        raise ValueError("Нужны конечные числа, непустой слой, положительные размер и масштаб")
    if min(travel, response, guard) < 0:
        raise ValueError("Ход, коэффициент и отступ должны быть неотрицательными")
    # Сначала масштаб вокруг опоры, затем добавочное смещение в координатах кадра.
    left = pivot + (start - pivot) * scale
    right = pivot + (end - pivot) * scale
    needed = travel * response + guard
    result = (-left - needed, right - size - needed)
    if not all(map(isfinite, result)):
        raise ValueError("Переполнение при расчёте границ")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--span", type=float, nargs=2, required=True, metavar=("START", "END"))
    parser.add_argument("--size", type=float, required=True, help="Длина кадра по оси")
    parser.add_argument("--pivot", type=float, required=True, help="Опора масштаба")
    parser.add_argument("--scale", type=float, required=True, help="Фактический множитель")
    parser.add_argument("--travel", type=float, required=True, help="Амплитуда в каждую сторону")
    parser.add_argument("--response", type=float, default=1, help="Множитель хода для слоя")
    parser.add_argument("--guard", type=float, default=0, help="Дополнительный запас с каждого края")
    args = parser.parse_args()
    try:
        start, end = margins(*args.span, args.size, args.pivot, args.scale,
                             args.travel, args.response, args.guard)
    except ValueError as error:
        parser.error(str(error))
    print(f"Остаток в начале оси {start:+.8g} px, в конце {end:+.8g} px")
    if min(start, end) < -1e-9:
        print("Запаса недостаточно")
        return 1
    print("По границам прямоугольника запаса хватает")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
