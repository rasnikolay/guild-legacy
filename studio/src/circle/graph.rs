//! Индекс в таблице — постоянный номер таланта. Нулевой узел доступен при любом распределении.
use super::{COUNT, Gift::*, Talent};

#[rustfmt::skip]
pub const TALENTS: [Talent; COUNT] = [
    Talent::new(-1, 0, 1, 0, Heart), // 0 Сердце гильдии
    Talent::new(0, 2, 1, 2, Attack), // 1 Твёрдая рука
    Talent::new(0, 2, 1, 2, Health), // 2 Крепкая сталь
    Talent::new(0, 2, 1, 2, Shield), // 3 Смена стойки
    Talent::new(0, 1, 1, 2, Group), // 4 Шаг вперёд
    Talent::new(0, 2, 1, 2, Shield), // 5 Отражение
    Talent::new(0, 1, 1, 2, Health), // 6 Выдержка
    Talent::new(0, 1, 1, 2, Single), // 7 На острие
    Talent::new(0, 2, 1, 2, Single), // 8 Один на один
    Talent::new(0, 2, 1, 2, Group), // 9 Широкая дуга
    Talent::new(0, 1, 1, 2, Shield), // 10 Ложный шаг
    Talent::new(0, 2, 1, 2, Attack), // 11 Тяжёлый замах
    Talent::new(0, 1, 1, 2, Single), // 12 Метка охотника
    Talent::new(0, 2, 1, 2, Health), // 13 Глоток воздуха
    Talent::new(0, 1, 1, 2, Shield), // 14 Сбить оружие
    Talent::new(0, 2, 1, 2, Attack), // 15 Серия ударов
    Talent::new(0, 3, 1, 4, Vanguard), // 16 Клятва крови
    Talent::new(0, 3, 1, 4, Guard), // 17 Последний рубеж
    Talent::new(0, 3, 1, 4, Duel), // 18 Вызов на бой
    Talent::new(1, 2, 1, 2, Attack), // 19 Походный шаг
    Talent::new(1, 2, 1, 2, Health), // 20 Подмога
    Talent::new(1, 2, 1, 2, Group), // 21 Круговая оборона
    Talent::new(1, 1, 1, 2, Group), // 22 Сигнальный рог
    Talent::new(1, 2, 1, 2, Shield), // 23 Прикрытие
    Talent::new(1, 1, 1, 2, Health), // 24 На подхвате
    Talent::new(1, 1, 1, 2, Group), // 25 Общий залп
    Talent::new(1, 2, 1, 2, Health), // 26 Рука помощи
    Talent::new(1, 2, 1, 2, Group), // 27 В клещи
    Talent::new(1, 1, 1, 2, Single), // 28 Второй номер
    Talent::new(1, 2, 1, 2, Attack), // 29 Наводчик
    Talent::new(1, 1, 1, 2, Health), // 30 На привале
    Talent::new(1, 2, 1, 2, Shield), // 31 Разный подход
    Talent::new(1, 1, 1, 2, Single), // 32 Передовой дозор
    Talent::new(1, 2, 1, 2, Group), // 33 Засада
    Talent::new(1, 3, 1, 4, Vanguard), // 34 Побратимы
    Talent::new(1, 3, 1, 4, Guard), // 35 Смена караула
    Talent::new(1, 3, 1, 4, Volley), // 36 По цепочке
    Talent::new(2, 2, 1, 2, Attack), // 37 Сосредоточение
    Talent::new(2, 2, 1, 2, Attack), // 38 Лёгкий жест
    Talent::new(2, 2, 1, 2, Health), // 39 Дальний зов
    Talent::new(2, 1, 1, 2, Group), // 40 На ходу
    Talent::new(2, 2, 1, 2, Single), // 41 Точная воля
    Talent::new(2, 1, 1, 2, Attack), // 42 Второе дыхание
    Talent::new(2, 1, 1, 2, Single), // 43 Память рук
    Talent::new(2, 2, 1, 2, Health), // 44 Избыток лечения
    Talent::new(2, 2, 1, 2, Shield), // 45 Сквозной выстрел
    Talent::new(2, 1, 1, 2, Group), // 46 Накопление
    Talent::new(2, 2, 1, 2, Single), // 47 Долгий след
    Talent::new(2, 1, 1, 2, Shield), // 48 Сорвать замысел
    Talent::new(2, 2, 1, 2, Health), // 49 Ближний круг
    Talent::new(2, 1, 1, 2, Group), // 50 Отложенный знак
    Talent::new(2, 2, 1, 2, Attack), // 51 Наследование
    Talent::new(2, 3, 1, 4, Vanguard), // 52 Двойной запас
    Talent::new(2, 3, 1, 4, Echo), // 53 Эхо мастерства
    Talent::new(2, 3, 1, 4, Rally), // 54 Слияние сил
    Talent::new(3, 2, 1, 2, Metal), // 55 Зоркий глаз
    Talent::new(3, 2, 1, 2, Metal), // 56 Добрый инструмент
    Talent::new(3, 2, 1, 2, Metal), // 57 Вместимость
    Talent::new(3, 1, 1, 2, Leader), // 58 Попутный сбор
    Talent::new(3, 2, 1, 2, Metal), // 59 Без отходов
    Talent::new(3, 1, 1, 2, Escort), // 60 Сортировка
    Talent::new(3, 1, 1, 2, Together), // 61 Быстрый сбор
    Talent::new(3, 2, 1, 2, Metal), // 62 Тайник
    Talent::new(3, 2, 1, 2, Alone), // 63 Бережная рубка
    Talent::new(3, 1, 1, 2, Together), // 64 Спасённый груз
    Talent::new(3, 2, 1, 2, Metal), // 65 Рабочий ритм
    Talent::new(3, 1, 1, 2, Escort), // 66 Ручной отбор
    Talent::new(3, 2, 1, 2, Alone), // 67 Обходная тропа
    Talent::new(3, 1, 1, 2, Metal), // 68 Норма сбора
    Talent::new(3, 2, 1, 2, Together), // 69 Обмен у склада
    Talent::new(3, 3, 1, 4, Watch), // 70 Долгая вахта
    Talent::new(3, 3, 1, 4, Caravan), // 71 Обоз гильдии
    Talent::new(3, 3, 1, 4, Exchange), // 72 Встречный обоз
    Talent::new(0, -1, 6, 1, Single), // 73 Чистый выпад
    Talent::new(0, -1, 8, 1, Single), // 74 Поворот клинка
    Talent::new(0, -1, 10, 1, Shield), // 75 Точная грань
    Talent::new(0, -1, 12, 1, Single), // 76 Верный прицел
    Talent::new(0, -1, 14, 1, Attack), // 77 Без замаха
    Talent::new(0, -1, 6, 1, Shield), // 78 Толстый обод
    Talent::new(0, -1, 8, 1, Health), // 79 Стальной хват
    Talent::new(0, -1, 10, 1, Attack), // 80 Лёгкая рукоять
    Talent::new(0, -1, 12, 1, Group), // 81 Плотный строй
    Talent::new(0, -1, 14, 1, Health), // 82 На изготовку
    Talent::new(0, -1, 6, 1, Health), // 83 Парирование
    Talent::new(0, -1, 8, 1, Health), // 84 Возврат сил
    Talent::new(0, -1, 10, 1, Single), // 85 Укол
    Talent::new(0, -1, 12, 1, Attack), // 86 Выпад из уклона
    Talent::new(0, -1, 14, 1, Health), // 87 Равновесие
    Talent::new(0, -1, 6, 1, Group), // 88 Разбег
    Talent::new(0, -1, 8, 1, Single), // 89 Подкат
    Talent::new(0, -1, 10, 1, Group), // 90 Наскок
    Talent::new(0, -1, 12, 1, Single), // 91 Преследование
    Talent::new(0, -1, 14, 1, Shield), // 92 Пролом
    Talent::new(0, -1, 6, 1, Health), // 93 Глухой блок
    Talent::new(0, -1, 8, 1, Shield), // 94 Рикошет
    Talent::new(0, -1, 10, 1, Attack), // 95 Обратный удар
    Talent::new(0, -1, 12, 1, Shield), // 96 Открытая брешь
    Talent::new(0, -1, 14, 1, Group), // 97 Натиск
    Talent::new(0, -1, 6, 1, Health), // 98 Запас здоровья
    Talent::new(0, -1, 8, 1, Health), // 99 Второй пульс
    Talent::new(0, -1, 10, 1, Health), // 100 Упорство
    Talent::new(0, -1, 12, 1, Health), // 101 Под латами
    Talent::new(0, -1, 14, 1, Health), // 102 Мягкая посадка
    Talent::new(0, -1, 6, 1, Health), // 103 Превозмогание
    Talent::new(0, -1, 8, 1, Group), // 104 Выход из кольца
    Talent::new(0, -1, 10, 1, Health), // 105 Стойкость
    Talent::new(0, -1, 12, 1, Health), // 106 Опора
    Talent::new(0, -1, 14, 1, Single), // 107 Воля к бою
    Talent::new(1, -1, 6, 1, Group), // 108 Перестроение
    Talent::new(1, -1, 8, 1, Health), // 109 Лёгкая поступь
    Talent::new(1, -1, 10, 1, Single), // 110 Разведка
    Talent::new(1, -1, 12, 1, Group), // 111 Дозор
    Talent::new(1, -1, 14, 1, Single), // 112 Следопыт
    Talent::new(1, -1, 6, 1, Health), // 113 Сухой паёк
    Talent::new(1, -1, 8, 1, Health), // 114 Передышка
    Talent::new(1, -1, 10, 1, Health), // 115 Бодрость
    Talent::new(1, -1, 12, 1, Attack), // 116 Разминка
    Talent::new(1, -1, 14, 1, Health), // 117 На смене
    Talent::new(1, -1, 6, 1, Health), // 118 Плечом к плечу
    Talent::new(1, -1, 8, 1, Shield), // 119 Встать ближе
    Talent::new(1, -1, 10, 1, Health), // 120 Под щитами
    Talent::new(1, -1, 12, 1, Group), // 121 Общий фронт
    Talent::new(1, -1, 14, 1, Shield), // 122 Локоть друга
    Talent::new(1, -1, 6, 1, Group), // 123 Первый зов
    Talent::new(1, -1, 8, 1, Attack), // 124 На помощь
    Talent::new(1, -1, 10, 1, Group), // 125 Сбор
    Talent::new(1, -1, 12, 1, Health), // 126 Держать строй
    Talent::new(1, -1, 14, 1, Health), // 127 Отход
    Talent::new(1, -1, 6, 1, Shield), // 128 Подставить щит
    Talent::new(1, -1, 8, 1, Health), // 129 Надёжный тыл
    Talent::new(1, -1, 10, 1, Group), // 130 Перехват
    Talent::new(1, -1, 12, 1, Shield), // 131 Опека
    Talent::new(1, -1, 14, 1, Health), // 132 Без страха
    Talent::new(1, -1, 6, 1, Health), // 133 Полевой лекарь
    Talent::new(1, -1, 8, 1, Health), // 134 Перевязка
    Talent::new(1, -1, 10, 1, Health), // 135 Караул
    Talent::new(1, -1, 12, 1, Shield), // 136 Заслон
    Talent::new(1, -1, 14, 1, Health), // 137 Передача позиции
    Talent::new(1, -1, 6, 1, Shield), // 138 Наконечник
    Talent::new(1, -1, 8, 1, Group), // 139 Одновременность
    Talent::new(1, -1, 10, 1, Single), // 140 Общая цель
    Talent::new(1, -1, 12, 1, Single), // 141 Натяжение
    Talent::new(1, -1, 14, 1, Shield), // 142 На тетиве
    Talent::new(2, -1, 6, 1, Single), // 143 Ясная мысль
    Talent::new(2, -1, 8, 1, Health), // 144 Собранность
    Talent::new(2, -1, 10, 1, Group), // 145 Ровный поток
    Talent::new(2, -1, 12, 1, Health), // 146 Внутренний запас
    Talent::new(2, -1, 14, 1, Attack), // 147 Сосредоточенный удар
    Talent::new(2, -1, 6, 1, Shield), // 148 Быстрый знак
    Talent::new(2, -1, 8, 1, Single), // 149 Лёгкое касание
    Talent::new(2, -1, 10, 1, Health), // 150 Отступной шаг
    Talent::new(2, -1, 12, 1, Attack), // 151 Смена хвата
    Talent::new(2, -1, 14, 1, Health), // 152 Мягкий переход
    Talent::new(2, -1, 6, 1, Health), // 153 Дальняя помощь
    Talent::new(2, -1, 8, 1, Group), // 154 Связующая нить
    Talent::new(2, -1, 10, 1, Health), // 155 Тёплый отклик
    Talent::new(2, -1, 12, 1, Health), // 156 Оберег
    Talent::new(2, -1, 14, 1, Shield), // 157 Зов сквозь строй
    Talent::new(2, -1, 6, 1, Group), // 158 Скользящий шаг
    Talent::new(2, -1, 8, 1, Shield), // 159 Гибкость
    Talent::new(2, -1, 10, 1, Single), // 160 Полёт стрелы
    Talent::new(2, -1, 12, 1, Group), // 161 Беглый огонь
    Talent::new(2, -1, 14, 1, Health), // 162 Ровное дыхание
    Talent::new(2, -1, 6, 1, Single), // 163 Фокус
    Talent::new(2, -1, 8, 1, Attack), // 164 Доведённый удар
    Talent::new(2, -1, 10, 1, Shield), // 165 Время на выбор
    Talent::new(2, -1, 12, 1, Single), // 166 Внимание
    Talent::new(2, -1, 14, 1, Health), // 167 Перенос защиты
    Talent::new(2, -1, 6, 1, Health), // 168 Запасной жест
    Talent::new(2, -1, 8, 1, Group), // 169 Ритм
    Talent::new(2, -1, 10, 1, Attack), // 170 Новый замах
    Talent::new(2, -1, 12, 1, Shield), // 171 Отдача
    Talent::new(2, -1, 14, 1, Health), // 172 Короткий отдых
    Talent::new(2, -1, 6, 1, Attack), // 173 Привычный жест
    Talent::new(2, -1, 8, 1, Group), // 174 Чередование
    Talent::new(2, -1, 10, 1, Shield), // 175 Связка
    Talent::new(2, -1, 12, 1, Single), // 176 Третий такт
    Talent::new(2, -1, 14, 1, Health), // 177 Прилив сил
    Talent::new(3, -1, 6, 1, Metal), // 178 Хвойная делянка
    Talent::new(3, -1, 8, 1, Alone), // 179 Бережный срез
    Talent::new(3, -1, 10, 1, Leader), // 180 Сбор смолы
    Talent::new(3, -1, 12, 1, Escort), // 181 Лесная тропа
    Talent::new(3, -1, 14, 1, Together), // 182 Сухостой
    Talent::new(3, -1, 6, 1, Metal), // 183 Железная нить
    Talent::new(3, -1, 8, 1, Escort), // 184 Чистая порода
    Talent::new(3, -1, 10, 1, Leader), // 185 Запас кирок
    Talent::new(3, -1, 12, 1, Metal), // 186 Пробная выемка
    Talent::new(3, -1, 14, 1, Alone), // 187 Глубина
    Talent::new(3, -1, 6, 1, Together), // 188 Крепкие ремни
    Talent::new(3, -1, 8, 1, Metal), // 189 Связки
    Talent::new(3, -1, 10, 1, Alone), // 190 Кожаный мешок
    Talent::new(3, -1, 12, 1, Escort), // 191 Укладка
    Talent::new(3, -1, 14, 1, Leader), // 192 Двойное дно
    Talent::new(3, -1, 6, 1, Metal), // 193 Каменная крошка
    Talent::new(3, -1, 8, 1, Leader), // 194 Вдоль дороги
    Talent::new(3, -1, 10, 1, Alone), // 195 Разведка склонов
    Talent::new(3, -1, 12, 1, Together), // 196 Сбор осколков
    Talent::new(3, -1, 14, 1, Escort), // 197 Песчаный берег
    Talent::new(3, -1, 6, 1, Leader), // 198 Тонкий распил
    Talent::new(3, -1, 8, 1, Alone), // 199 Стружка
    Talent::new(3, -1, 10, 1, Metal), // 200 Просеивание
    Talent::new(3, -1, 12, 1, Escort), // 201 Отбор
    Talent::new(3, -1, 14, 1, Metal), // 202 Повторная плавка
    Talent::new(3, -1, 6, 1, Escort), // 203 По заказу
    Talent::new(3, -1, 8, 1, Alone), // 204 Разгрузка
    Talent::new(3, -1, 10, 1, Together), // 205 Отдельный ящик
    Talent::new(3, -1, 12, 1, Metal), // 206 Запас тары
    Talent::new(3, -1, 14, 1, Leader), // 207 Поиск меток
    Talent::new(3, -1, 6, 1, Leader), // 208 Лесоруб
    Talent::new(3, -1, 8, 1, Alone), // 209 Каменотёс
    Talent::new(3, -1, 10, 1, Escort), // 210 Рудокоп
    Talent::new(3, -1, 12, 1, Metal), // 211 Травник
    Talent::new(3, -1, 14, 1, Together), // 212 Обратный путь
    Talent::new(0, -1, 6, 1, Single), // 213 Дистанция боя
    Talent::new(0, -1, 8, 1, Single), // 214 Чтение стойки
    Talent::new(0, -1, 10, 1, Single), // 215 Личный счёт
    Talent::new(0, -1, 12, 1, Health), // 216 Хладнокровие
    Talent::new(0, -1, 14, 1, Single), // 217 Охота в одиночку
    Talent::new(0, -1, 6, 1, Group), // 218 Охват
    Talent::new(0, -1, 8, 1, Group), // 219 Вихрь
    Talent::new(0, -1, 10, 1, Group), // 220 Размах
    Talent::new(0, -1, 12, 1, Shield), // 221 Крепкая кисть
    Talent::new(0, -1, 14, 1, Group), // 222 Гуща боя
    Talent::new(0, -1, 6, 1, Group), // 223 Увод плеча
    Talent::new(0, -1, 8, 1, Health), // 224 Уступ
    Talent::new(0, -1, 10, 1, Health), // 225 Лёгкие ноги
    Talent::new(0, -1, 12, 1, Health), // 226 Изворот
    Talent::new(0, -1, 14, 1, Single), // 227 Теневая атака
    Talent::new(0, -1, 6, 1, Shield), // 228 Раскол
    Talent::new(0, -1, 8, 1, Shield), // 229 Точка удара
    Talent::new(0, -1, 10, 1, Single), // 230 Сильное плечо
    Talent::new(0, -1, 12, 1, Attack), // 231 Вес клинка
    Talent::new(0, -1, 14, 1, Health), // 232 Подготовка ног
    Talent::new(0, -1, 6, 1, Single), // 233 Глазомер
    Talent::new(0, -1, 8, 1, Single), // 234 Первый след
    Talent::new(0, -1, 10, 1, Group), // 235 Сближение
    Talent::new(0, -1, 12, 1, Single), // 236 Короткий лук
    Talent::new(0, -1, 14, 1, Shield), // 237 Уязвимое место
    Talent::new(0, -1, 6, 1, Health), // 238 Полная грудь
    Talent::new(0, -1, 8, 1, Health), // 239 Неспешный шаг
    Talent::new(0, -1, 10, 1, Health), // 240 Отдых у стены
    Talent::new(0, -1, 12, 1, Health), // 241 Перевести дух
    Talent::new(0, -1, 14, 1, Health), // 242 Восстановление
    Talent::new(0, -1, 6, 1, Shield), // 243 По запястью
    Talent::new(0, -1, 8, 1, Single), // 244 Выкрутить руку
    Talent::new(0, -1, 10, 1, Group), // 245 Вразрез
    Talent::new(0, -1, 12, 1, Shield), // 246 Сорвать удар
    Talent::new(0, -1, 14, 1, Health), // 247 Беззащитность
    Talent::new(0, -1, 6, 1, Group), // 248 Два в такт
    Talent::new(0, -1, 8, 1, Attack), // 249 Непрерывность
    Talent::new(0, -1, 10, 1, Attack), // 250 Удар в колено
    Talent::new(0, -1, 12, 1, Shield), // 251 Удар сверху
    Talent::new(0, -1, 14, 1, Single), // 252 Ускорение
    Talent::new(1, -1, 6, 1, Health), // 253 Поднять с земли
    Talent::new(1, -1, 8, 1, Shield), // 254 Вытащить из боя
    Talent::new(1, -1, 10, 1, Health), // 255 Сквозь огонь
    Talent::new(1, -1, 12, 1, Health), // 256 Помочь встать
    Talent::new(1, -1, 14, 1, Health), // 257 Живая поддержка
    Talent::new(1, -1, 6, 1, Group), // 258 Обход слева
    Talent::new(1, -1, 8, 1, Attack), // 259 Удар справа
    Talent::new(1, -1, 10, 1, Group), // 260 Охват с тыла
    Talent::new(1, -1, 12, 1, Shield), // 261 Перекрыть путь
    Talent::new(1, -1, 14, 1, Single), // 262 Зажим
    Talent::new(1, -1, 6, 1, Single), // 263 Пристрелка
    Talent::new(1, -1, 8, 1, Attack), // 264 На опережение
    Talent::new(1, -1, 10, 1, Single), // 265 Не дать уйти
    Talent::new(1, -1, 12, 1, Group), // 266 Подавление
    Talent::new(1, -1, 14, 1, Shield), // 267 Запасная стрела
    Talent::new(1, -1, 6, 1, Single), // 268 Сторожевой глаз
    Talent::new(1, -1, 8, 1, Group), // 269 Неотступность
    Talent::new(1, -1, 10, 1, Single), // 270 Острый слух
    Talent::new(1, -1, 12, 1, Single), // 271 Общий прицел
    Talent::new(1, -1, 14, 1, Shield), // 272 Взять на мушку
    Talent::new(1, -1, 6, 1, Health), // 273 Тихий час
    Talent::new(1, -1, 8, 1, Health), // 274 Короткая стоянка
    Talent::new(1, -1, 10, 1, Health), // 275 По очереди
    Talent::new(1, -1, 12, 1, Attack), // 276 Запас бинтов
    Talent::new(1, -1, 14, 1, Health), // 277 Отдохнувший
    Talent::new(1, -1, 6, 1, Attack), // 278 Смена оружия
    Talent::new(1, -1, 8, 1, Health), // 279 Под огнём
    Talent::new(1, -1, 10, 1, Shield), // 280 Точный прокол
    Talent::new(1, -1, 12, 1, Single), // 281 На расстоянии
    Talent::new(1, -1, 14, 1, Group), // 282 Свободная рука
    Talent::new(1, -1, 6, 1, Single), // 283 Тихая разведка
    Talent::new(1, -1, 8, 1, Group), // 284 Выгодная позиция
    Talent::new(1, -1, 10, 1, Single), // 285 Тайный подход
    Talent::new(1, -1, 12, 1, Shield), // 286 Граница строя
    Talent::new(1, -1, 14, 1, Attack), // 287 Впереди всех
    Talent::new(1, -1, 6, 1, Shield), // 288 Тонкая нить
    Talent::new(1, -1, 8, 1, Group), // 289 Длинный шнур
    Talent::new(1, -1, 10, 1, Single), // 290 Узел
    Talent::new(1, -1, 12, 1, Shield), // 291 Без шума
    Talent::new(1, -1, 14, 1, Single), // 292 Верный момент
    Talent::new(2, -1, 6, 1, Health), // 293 Мера помощи
    Talent::new(2, -1, 8, 1, Health), // 294 Лечебный круг
    Talent::new(2, -1, 10, 1, Health), // 295 Щит целителя
    Talent::new(2, -1, 12, 1, Health), // 296 Здоровый запас
    Talent::new(2, -1, 14, 1, Health), // 297 Бескорыстие
    Talent::new(2, -1, 6, 1, Single), // 298 Прямая линия
    Talent::new(2, -1, 8, 1, Attack), // 299 Сильный бросок
    Talent::new(2, -1, 10, 1, Shield), // 300 Зазор
    Talent::new(2, -1, 12, 1, Group), // 301 Навылет
    Talent::new(2, -1, 14, 1, Shield), // 302 Лёгкий снаряд
    Talent::new(2, -1, 6, 1, Attack), // 303 Предел заряда
    Talent::new(2, -1, 8, 1, Single), // 304 Спокойная рука
    Talent::new(2, -1, 10, 1, Health), // 305 Накопить силы
    Talent::new(2, -1, 12, 1, Health), // 306 Без спешки
    Talent::new(2, -1, 14, 1, Health), // 307 Твёрдая опора
    Talent::new(2, -1, 6, 1, Group), // 308 Граница круга
    Talent::new(2, -1, 8, 1, Group), // 309 Медленная волна
    Talent::new(2, -1, 10, 1, Shield), // 310 Отпечаток
    Talent::new(2, -1, 12, 1, Group), // 311 В центре удара
    Talent::new(2, -1, 14, 1, Single), // 312 Вслед за целью
    Talent::new(2, -1, 6, 1, Single), // 313 Решительный жест
    Talent::new(2, -1, 8, 1, Shield), // 314 Срыв
    Talent::new(2, -1, 10, 1, Attack), // 315 Разрыв чар
    Talent::new(2, -1, 12, 1, Group), // 316 Обратная волна
    Talent::new(2, -1, 14, 1, Health), // 317 Передышка мага
    Talent::new(2, -1, 6, 1, Health), // 318 Самопомощь
    Talent::new(2, -1, 8, 1, Health), // 319 Внутренний щит
    Talent::new(2, -1, 10, 1, Health), // 320 Свой темп
    Talent::new(2, -1, 12, 1, Shield), // 321 Личная защита
    Talent::new(2, -1, 14, 1, Group), // 322 Под давлением
    Talent::new(2, -1, 6, 1, Single), // 323 Чуткий знак
    Talent::new(2, -1, 8, 1, Health), // 324 Долгое ожидание
    Talent::new(2, -1, 10, 1, Shield), // 325 Внезапность
    Talent::new(2, -1, 12, 1, Attack), // 326 Быстрая печать
    Talent::new(2, -1, 14, 1, Group), // 327 Возврат знака
    Talent::new(2, -1, 6, 1, Single), // 328 Новая мишень
    Talent::new(2, -1, 8, 1, Health), // 329 Запасной план
    Talent::new(2, -1, 10, 1, Group), // 330 Удачный перенос
    Talent::new(2, -1, 12, 1, Attack), // 331 На замену
    Talent::new(2, -1, 14, 1, Shield), // 332 Без промедления
    Talent::new(3, -1, 6, 1, Alone), // 333 Укрыть руду
    Talent::new(3, -1, 8, 1, Metal), // 334 Под навесом
    Talent::new(3, -1, 10, 1, Escort), // 335 Закладки
    Talent::new(3, -1, 12, 1, Together), // 336 Путевой знак
    Talent::new(3, -1, 14, 1, Leader), // 337 Скрытый запас
    Talent::new(3, -1, 6, 1, Leader), // 338 Молодая поросль
    Talent::new(3, -1, 8, 1, Metal), // 339 Густой лес
    Talent::new(3, -1, 10, 1, Escort), // 340 Уход за лесом
    Talent::new(3, -1, 12, 1, Alone), // 341 Щадящий срез
    Talent::new(3, -1, 14, 1, Together), // 342 Знакомый лес
    Talent::new(3, -1, 6, 1, Together), // 343 Страховочный трос
    Talent::new(3, -1, 8, 1, Escort), // 344 Туже затянуть
    Talent::new(3, -1, 10, 1, Alone), // 345 Ценные образцы
    Talent::new(3, -1, 12, 1, Metal), // 346 Срочная укладка
    Talent::new(3, -1, 14, 1, Leader), // 347 Путь к выходу
    Talent::new(3, -1, 6, 1, Metal), // 348 Мерный стук
    Talent::new(3, -1, 8, 1, Escort), // 349 Полная смена
    Talent::new(3, -1, 10, 1, Together), // 350 Без остановки
    Talent::new(3, -1, 12, 1, Alone), // 351 Крепкая кирка
    Talent::new(3, -1, 14, 1, Leader), // 352 Верный удар
    Talent::new(3, -1, 6, 1, Alone), // 353 Промывка
    Talent::new(3, -1, 8, 1, Metal), // 354 Крупное сито
    Talent::new(3, -1, 10, 1, Leader), // 355 Целый камень
    Talent::new(3, -1, 12, 1, Together), // 356 Опытный взгляд
    Talent::new(3, -1, 14, 1, Escort), // 357 Быстрые пальцы
    Talent::new(3, -1, 6, 1, Alone), // 358 Луговая тропа
    Talent::new(3, -1, 8, 1, Escort), // 359 Второй склон
    Talent::new(3, -1, 10, 1, Metal), // 360 Короткий крюк
    Talent::new(3, -1, 12, 1, Together), // 361 Придорожный лес
    Talent::new(3, -1, 14, 1, Leader), // 362 Свободный карман
    Talent::new(3, -1, 6, 1, Escort), // 363 По списку
    Talent::new(3, -1, 8, 1, Together), // 364 Последняя горсть
    Talent::new(3, -1, 10, 1, Alone), // 365 Подсчёт
    Talent::new(3, -1, 12, 1, Leader), // 366 По весу
    Talent::new(3, -1, 14, 1, Metal), // 367 Досрочная сдача
    Talent::new(3, -1, 6, 1, Together), // 368 Удачный торг
    Talent::new(3, -1, 8, 1, Metal), // 369 Крупная сделка
    Talent::new(3, -1, 10, 1, Escort), // 370 Без очереди
    Talent::new(3, -1, 12, 1, Alone), // 371 Проверка веса
    Talent::new(3, -1, 14, 1, Leader), // 372 Довесок
];

// Концы неориентированного ребра и отметка перехода между ветвями.
#[rustfmt::skip]
pub const LINKS: [(u16, u16, bool); 424] = [
    (1, 73, false),
    (1, 74, false),
    (1, 75, false),
    (1, 76, false),
    (1, 77, false),
    (2, 78, false),
    (2, 79, false),
    (2, 80, false),
    (2, 81, false),
    (2, 82, false),
    (3, 83, false),
    (3, 84, false),
    (3, 85, false),
    (3, 86, false),
    (3, 87, false),
    (4, 88, false),
    (4, 89, false),
    (4, 90, false),
    (4, 91, false),
    (4, 92, false),
    (5, 93, false),
    (5, 94, false),
    (5, 95, false),
    (5, 96, false),
    (5, 97, false),
    (6, 98, false),
    (6, 99, false),
    (6, 100, false),
    (6, 101, false),
    (6, 102, false),
    (7, 103, false),
    (7, 104, false),
    (7, 105, false),
    (7, 106, false),
    (7, 107, false),
    (19, 108, false),
    (19, 109, false),
    (19, 110, false),
    (19, 111, false),
    (19, 112, false),
    (20, 113, false),
    (20, 114, false),
    (20, 115, false),
    (20, 116, false),
    (20, 117, false),
    (21, 118, false),
    (21, 119, false),
    (21, 120, false),
    (21, 121, false),
    (21, 122, false),
    (22, 123, false),
    (22, 124, false),
    (22, 125, false),
    (22, 126, false),
    (22, 127, false),
    (23, 128, false),
    (23, 129, false),
    (23, 130, false),
    (23, 131, false),
    (23, 132, false),
    (24, 133, false),
    (24, 134, false),
    (24, 135, false),
    (24, 136, false),
    (24, 137, false),
    (25, 138, false),
    (25, 139, false),
    (25, 140, false),
    (25, 141, false),
    (25, 142, false),
    (37, 143, false),
    (37, 144, false),
    (37, 145, false),
    (37, 146, false),
    (37, 147, false),
    (38, 148, false),
    (38, 149, false),
    (38, 150, false),
    (38, 151, false),
    (38, 152, false),
    (39, 153, false),
    (39, 154, false),
    (39, 155, false),
    (39, 156, false),
    (39, 157, false),
    (40, 158, false),
    (40, 159, false),
    (40, 160, false),
    (40, 161, false),
    (40, 162, false),
    (41, 163, false),
    (41, 164, false),
    (41, 165, false),
    (41, 166, false),
    (41, 167, false),
    (42, 168, false),
    (42, 169, false),
    (42, 170, false),
    (42, 171, false),
    (42, 172, false),
    (43, 173, false),
    (43, 174, false),
    (43, 175, false),
    (43, 176, false),
    (43, 177, false),
    (55, 178, false),
    (55, 179, false),
    (55, 180, false),
    (55, 181, false),
    (55, 182, false),
    (56, 183, false),
    (56, 184, false),
    (56, 185, false),
    (56, 186, false),
    (56, 187, false),
    (57, 188, false),
    (57, 189, false),
    (57, 190, false),
    (57, 191, false),
    (57, 192, false),
    (58, 193, false),
    (58, 194, false),
    (58, 195, false),
    (58, 196, false),
    (58, 197, false),
    (59, 198, false),
    (59, 199, false),
    (59, 200, false),
    (59, 201, false),
    (59, 202, false),
    (60, 203, false),
    (60, 204, false),
    (60, 205, false),
    (60, 206, false),
    (60, 207, false),
    (61, 208, false),
    (61, 209, false),
    (61, 210, false),
    (61, 211, false),
    (61, 212, false),
    (8, 213, false),
    (8, 214, false),
    (8, 215, false),
    (8, 216, false),
    (8, 217, false),
    (9, 218, false),
    (9, 219, false),
    (9, 220, false),
    (9, 221, false),
    (9, 222, false),
    (10, 223, false),
    (10, 224, false),
    (10, 225, false),
    (10, 226, false),
    (10, 227, false),
    (11, 228, false),
    (11, 229, false),
    (11, 230, false),
    (11, 231, false),
    (11, 232, false),
    (12, 233, false),
    (12, 234, false),
    (12, 235, false),
    (12, 236, false),
    (12, 237, false),
    (13, 238, false),
    (13, 239, false),
    (13, 240, false),
    (13, 241, false),
    (13, 242, false),
    (14, 243, false),
    (14, 244, false),
    (14, 245, false),
    (14, 246, false),
    (14, 247, false),
    (15, 248, false),
    (15, 249, false),
    (15, 250, false),
    (15, 251, false),
    (15, 252, false),
    (26, 253, false),
    (26, 254, false),
    (26, 255, false),
    (26, 256, false),
    (26, 257, false),
    (27, 258, false),
    (27, 259, false),
    (27, 260, false),
    (27, 261, false),
    (27, 262, false),
    (28, 263, false),
    (28, 264, false),
    (28, 265, false),
    (28, 266, false),
    (28, 267, false),
    (29, 268, false),
    (29, 269, false),
    (29, 270, false),
    (29, 271, false),
    (29, 272, false),
    (30, 273, false),
    (30, 274, false),
    (30, 275, false),
    (30, 276, false),
    (30, 277, false),
    (31, 278, false),
    (31, 279, false),
    (31, 280, false),
    (31, 281, false),
    (31, 282, false),
    (32, 283, false),
    (32, 284, false),
    (32, 285, false),
    (32, 286, false),
    (32, 287, false),
    (33, 288, false),
    (33, 289, false),
    (33, 290, false),
    (33, 291, false),
    (33, 292, false),
    (44, 293, false),
    (44, 294, false),
    (44, 295, false),
    (44, 296, false),
    (44, 297, false),
    (45, 298, false),
    (45, 299, false),
    (45, 300, false),
    (45, 301, false),
    (45, 302, false),
    (46, 303, false),
    (46, 304, false),
    (46, 305, false),
    (46, 306, false),
    (46, 307, false),
    (47, 308, false),
    (47, 309, false),
    (47, 310, false),
    (47, 311, false),
    (47, 312, false),
    (48, 313, false),
    (48, 314, false),
    (48, 315, false),
    (48, 316, false),
    (48, 317, false),
    (49, 318, false),
    (49, 319, false),
    (49, 320, false),
    (49, 321, false),
    (49, 322, false),
    (50, 323, false),
    (50, 324, false),
    (50, 325, false),
    (50, 326, false),
    (50, 327, false),
    (51, 328, false),
    (51, 329, false),
    (51, 330, false),
    (51, 331, false),
    (51, 332, false),
    (62, 333, false),
    (62, 334, false),
    (62, 335, false),
    (62, 336, false),
    (62, 337, false),
    (63, 338, false),
    (63, 339, false),
    (63, 340, false),
    (63, 341, false),
    (63, 342, false),
    (64, 343, false),
    (64, 344, false),
    (64, 345, false),
    (64, 346, false),
    (64, 347, false),
    (65, 348, false),
    (65, 349, false),
    (65, 350, false),
    (65, 351, false),
    (65, 352, false),
    (66, 353, false),
    (66, 354, false),
    (66, 355, false),
    (66, 356, false),
    (66, 357, false),
    (67, 358, false),
    (67, 359, false),
    (67, 360, false),
    (67, 361, false),
    (67, 362, false),
    (68, 363, false),
    (68, 364, false),
    (68, 365, false),
    (68, 366, false),
    (68, 367, false),
    (69, 368, false),
    (69, 369, false),
    (69, 370, false),
    (69, 371, false),
    (69, 372, false),
    (0, 75, false),
    (77, 79, false),
    (73, 87, false),
    (82, 90, false),
    (78, 97, false),
    (83, 96, false),
    (84, 101, false),
    (92, 105, false),
    (88, 215, false),
    (93, 214, false),
    (94, 222, false),
    (98, 221, false),
    (99, 226, false),
    (107, 230, false),
    (103, 235, false),
    (217, 234, false),
    (213, 241, false),
    (218, 240, false),
    (219, 245, false),
    (223, 244, false),
    (224, 251, false),
    (228, 16, false),
    (236, 16, false),
    (233, 17, false),
    (238, 17, false),
    (246, 17, false),
    (243, 18, false),
    (248, 18, false),
    (0, 110, false),
    (112, 113, false),
    (108, 121, false),
    (116, 123, false),
    (117, 129, false),
    (122, 128, false),
    (118, 135, false),
    (125, 138, false),
    (126, 254, false),
    (131, 253, false),
    (132, 261, false),
    (137, 260, false),
    (133, 265, false),
    (140, 268, false),
    (141, 275, false),
    (256, 274, false),
    (257, 279, false),
    (262, 278, false),
    (258, 285, false),
    (267, 284, false),
    (263, 289, false),
    (271, 34, false),
    (276, 34, false),
    (273, 35, false),
    (281, 35, false),
    (286, 35, false),
    (283, 36, false),
    (291, 36, false),
    (0, 146, false),
    (143, 150, false),
    (144, 153, false),
    (148, 161, false),
    (149, 167, false),
    (154, 166, false),
    (155, 168, false),
    (158, 176, false),
    (159, 296, false),
    (163, 295, false),
    (164, 302, false),
    (170, 301, false),
    (171, 303, false),
    (173, 310, false),
    (174, 317, false),
    (293, 316, false),
    (294, 321, false),
    (298, 320, false),
    (299, 323, false),
    (305, 327, false),
    (306, 328, false),
    (308, 52, false),
    (313, 52, false),
    (315, 53, false),
    (318, 53, false),
    (324, 53, false),
    (326, 54, false),
    (330, 54, false),
    (0, 178, false),
    (180, 186, false),
    (181, 188, false),
    (184, 196, false),
    (185, 199, false),
    (189, 198, false),
    (190, 203, false),
    (193, 212, false),
    (194, 334, false),
    (201, 333, false),
    (202, 339, false),
    (205, 338, false),
    (206, 343, false),
    (209, 352, false),
    (210, 353, false),
    (336, 357, false),
    (337, 359, false),
    (340, 358, false),
    (341, 364, false),
    (345, 363, false),
    (346, 368, false),
    (350, 70, false),
    (354, 70, false),
    (356, 71, false),
    (361, 71, false),
    (365, 71, false),
    (367, 72, false),
    (370, 72, false),
    (191, 115, true),
    (347, 139, true),
    (372, 269, true),
    (119, 81, true),
    (264, 106, true),
    (288, 231, true),
    (85, 152, true),
    (225, 177, true),
    (250, 311, true),
    (156, 183, true),
    (307, 208, true),
    (332, 348, true),
];
