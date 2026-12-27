//! Учебный дом после ремонта и первого заказа лесопилки. Все данные живут
//! только в этом окне. План и цены определяет Village, остатки учитывает стенд.
use guild_systems::{
    building::{
        Action, BuildingId, BuildingPlan, Context, Cost, Error, Level, Place, PlotId, Presence,
        Preview, Resident, RoomId, RoomPlan, Rules, SlotPlan, Snapshot, Terms, Village,
    },
    ids::HeroId,
    treasury::{Amount, Treasury},
};
use serde_json::{Value, json};
use std::collections::BTreeMap;

const STALE: &str = "Выберите действие на текущем плане.";
const INVALID: &str = "Не удалось проверить план дома.";
const ANCHOR: BuildingId = BuildingId(1);
const WING: BuildingId = BuildingId(2);
const MANOR: PlotId = PlotId(2);
const TOWER: PlotId = PlotId(3);
const HALL: RoomId = RoomId(1);
const MINE: RoomId = RoomId(9);
const SURFACE: u16 = 8;
const TOTAL: u16 = SURFACE + 4;
const GOLD: u32 = 1;
const WOOD: u32 = 2;
const RESIDENT: Resident = Resident::Hero(HeroId::FIRST);

const ROOMS: [(RoomId, &str, &str, &str); 9] = [
    (HALL, "Зал совета", "hall", "Планирование вылазок"),
    (RoomId(2), "Склад", "store", "Хранение припасов"),
    (RoomId(3), "Таверна", "rest", "Отдых отряда"),
    (RoomId(4), "Кузница", "forge", "Улучшение оружия"),
    (RoomId(5), "Библиотека", "study", "Исследования"),
    (RoomId(6), "Покои", "home", "Жильё для героев"),
    (RoomId(7), "Оранжерея", "garden", "Выращивание трав"),
    (RoomId(8), "Стрельбище", "range", "Обучение стрельбе"),
    (MINE, "Рудник", "mine", "Добыча руды"),
];

fn place(slot: u16) -> Place {
    Place {
        building: if slot == 1 { ANCHOR } else { WING },
        slot,
    }
}

fn rules() -> Rules {
    let rooms = ROOMS
        .into_iter()
        .map(|(id, title, _, effect)| {
            let levels = [(40, 30, 50), (25, 20, 30), (50, 40, 30)]
                .into_iter()
                .map(|(gold, wood, fame)| Level {
                    effect_key: effect.into(),
                    terms: Terms {
                        cost: Cost::from([(GOLD, gold), (WOOD, wood)]),
                        fame,
                        min_guild_level: 4,
                    },
                })
                .collect();
            (
                id,
                RoomPlan {
                    name_key: title.into(),
                    levels,
                },
            )
        })
        .collect();
    let anchor = BuildingPlan {
        name_key: "Зал совета".into(),
        plots: [PlotId(1)].into(),
        slots: [(
            1,
            SlotPlan {
                compatible: [HALL].into(),
                unlock: None,
            },
        )]
        .into(),
        purchase: Terms::default(),
    };
    let slots = (2..=TOTAL)
        .map(|slot| {
            let below = slot > SURFACE;
            let compatible = ROOMS
                .iter()
                .map(|r| r.0)
                .filter(|&id| id != HALL && (below || id != MINE))
                .collect();
            let unlock = below.then(|| Terms {
                cost: Cost::from([(GOLD, 20)]),
                fame: 0,
                min_guild_level: 5,
            });
            (slot, SlotPlan { compatible, unlock })
        })
        .collect();
    let wing = BuildingPlan {
        name_key: "Дом".into(),
        plots: [MANOR, TOWER].into(),
        slots,
        purchase: Terms::default(),
    };
    Rules {
        buildings: [(ANCHOR, anchor), (WING, wing)].into(),
        rooms,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Budget {
    treasury: Treasury,
    wood: u64,
    fame: u64,
}

impl Budget {
    fn level(self) -> u16 {
        if self.fame >= 100 { 5 } else { 4 }
    }

    fn after(self, terms: &Terms) -> Result<Self, &'static str> {
        let mut next = self;
        for (&resource, &amount) in &terms.cost {
            match resource {
                GOLD => {
                    next.treasury = next
                        .treasury
                        .pay(Amount {
                            gold: amount,
                            metal: 0,
                        })
                        .map_err(|_| "Не хватает золота.")?
                }
                WOOD => {
                    next.wood = next
                        .wood
                        .checked_sub(amount)
                        .ok_or("Не хватает древесины.")?
                }
                _ => return Err(INVALID),
            }
        }
        next.fame = next.fame.checked_add(terms.fame).ok_or(INVALID)?;
        Ok(next)
    }
}

fn reason(error: Error) -> &'static str {
    match error {
        Error::IncompatiblePlot(ANCHOR, _) | Error::IncompatibleRoom(HALL, _) => {
            "Зал совета закреплён на первом месте."
        }
        Error::IncompatibleRoom(MINE, _) => "Рудник можно разместить только под землёй.",
        Error::GuildLevelRequired(5) => "Нужен 5-й уровень гильдии.",
        Error::Locked(_) => "Сначала откройте подземное место.",
        Error::MaxLevel(_) => "Достигнут высший уровень.",
        Error::Unchanged => "Выберите другое место.",
        Error::Stale => STALE,
        _ => INVALID,
    }
}

fn occupant(plan: &Snapshot, slot: u16) -> Option<RoomId> {
    plan.rooms
        .iter()
        .find_map(|(&id, room)| (room.place == place(slot)).then_some(id))
}

fn layout(plan: &Snapshot) -> &'static str {
    if plan.buildings[&WING] == MANOR {
        "Усадьба"
    } else {
        "Башня"
    }
}

enum Mode {
    Browse,
    Moving(RoomId),
    Review(Box<Preview>),
}

#[derive(Clone, Copy)]
enum Command {
    Select(u16),
    Preview(Action),
    Move(RoomId),
    Cancel,
    Confirm,
}

// Храним только команды, доступные в последнем показанном окне.
#[derive(Default)]
struct Keys {
    prefix: String,
    serial: u64,
    commands: BTreeMap<String, Command>,
}

impl Keys {
    fn issue(&mut self, command: Command) -> String {
        let key = format!(
            "{}:estate:{}:{}",
            self.prefix,
            self.serial,
            self.commands.len()
        );
        self.commands.insert(key.clone(), command);
        key
    }

    fn button(&mut self, title: &str, command: Command, error: Option<&str>) -> Value {
        let key = if error.is_none() {
            self.issue(command)
        } else {
            String::new()
        };
        json!({"title":title, "key":key, "enabled":error.is_none(), "reason":error.unwrap_or_default()})
    }
}

pub struct Demo {
    rules: Rules,
    residents: BTreeMap<Resident, Presence>,
    village: Village,
    budget: Budget,
    selected: u16,
    mode: Mode,
    keys: Keys,
    status: &'static str,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let rules = rules();
        let residents = [(RESIDENT, Presence::Home)].into();
        let budget = Budget {
            treasury: Treasury::from_validated(
                Amount {
                    gold: 500,
                    metal: 0,
                },
                1,
            ),
            wood: 360,
            fame: 0,
        };
        let ctx = Context {
            rules: &rules,
            residents: &residents,
            guild_level: budget.level(),
        };
        let legacy = Village::from_legacy(
            [(ANCHOR, PlotId(1)), (WING, MANOR)].into(),
            (1..=4).map(|slot| (RoomId(u32::from(slot)), place(slot))),
            ctx,
        )
        .map_err(reason)?;
        let mut plan = legacy.snapshot().clone();
        plan.bindings.insert(RESIDENT, RoomId(4));
        let village = Village::restore(plan, ctx).map_err(reason)?;
        Ok(Self {
            rules,
            residents,
            village,
            budget,
            selected: 5,
            mode: Mode::Browse,
            keys: Keys::default(),
            status: "Выберите место на плане. Примерка бесплатна.",
        })
    }

    fn context(&self) -> Context<'_> {
        Context {
            rules: &self.rules,
            guild_level: self.budget.level(),
            residents: &self.residents,
        }
    }

    fn preview(&self, action: Action) -> Result<Preview, &'static str> {
        self.village
            .preview(self.village.snapshot().revision, action, self.context())
            .map_err(reason)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if prefix.is_empty() || self.keys.prefix != prefix {
            return Err(STALE.into());
        }
        let command = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("key"))
            .and_then(Value::as_str)
            .and_then(|key| self.keys.commands.get(key))
            .copied()
            .ok_or(STALE)?;
        self.status = match command {
            Command::Select(slot) => {
                self.selected = slot;
                "Выберите действие для этого места."
            }
            Command::Move(id) => {
                self.mode = Mode::Moving(id);
                "Выберите другое место. Занятые комнаты поменяются местами."
            }
            Command::Cancel => {
                self.mode = Mode::Browse;
                "План и казна остались прежними."
            }
            Command::Preview(action) => {
                self.mode = Mode::Review(Box::new(self.preview(action)?));
                "Примерка. Изменения ещё не приняты."
            }
            Command::Confirm => {
                self.confirm()?;
                "План принят. Казна и слава учтены."
            }
        };
        self.keys.commands.clear();
        Ok(())
    }

    fn confirm(&mut self) -> Result<(), String> {
        let Mode::Review(shown) = &self.mode else {
            return Err(STALE.into());
        };
        // confirm потребляет Preview. Сверяем повторный расчёт целиком, чтобы
        // при любом отказе сохранить и показанную примерку, и её команды.
        let current = self.preview(shown.action())?;
        if current != **shown {
            return Err(STALE.into());
        }
        let proposal = self
            .village
            .confirm(current, self.context())
            .map_err(reason)?;
        let budget = self.budget.after(&proposal.terms)?;
        self.selected = self.focus(shown);
        self.village = proposal.next;
        self.budget = budget;
        self.mode = Mode::Browse;
        Ok(())
    }

    fn focus(&self, offer: &Preview) -> u16 {
        match offer.action() {
            Action::Move(id, _) | Action::Swap(id, _) => offer.after().rooms[&id].place.slot,
            _ => self.selected,
        }
    }

    fn locked(&self, plan: &Snapshot, slot: u16) -> bool {
        let p = place(slot);
        self.rules.buildings[&p.building].slots[&slot]
            .unlock
            .is_some()
            && !plan.unlocked.contains(&p)
    }

    fn plots(&self, plan: &Snapshot, focus: u16, keys: &mut Keys) -> Vec<Value> {
        (1..=TOTAL)
            .map(|slot| {
                let room = occupant(plan, slot);
                let key = match self.mode {
                    Mode::Review(_) => String::new(),
                    Mode::Browse => keys.issue(Command::Select(slot)),
                    Mode::Moving(id) => {
                        let action = match room {
                            Some(other) => Action::Swap(id, other),
                            None => Action::Move(id, place(slot)),
                        };
                        keys.issue(Command::Preview(action))
                    }
                };
                let (title, art, level) = if let Some(id) = room {
                    let art = ROOMS.iter().find(|r| r.0 == id).map_or("room", |r| r.2);
                    (
                        self.rules.rooms[&id].name_key.as_str(),
                        art,
                        format!("Ур. {}", plan.rooms[&id].level),
                    )
                } else if self.locked(plan, slot) {
                    ("Закрыто", "empty", String::new())
                } else {
                    ("Свободно", "empty", String::new())
                };
                json!({"title":title,"art":art,"level":level,"key":key,
                "selected":slot == focus,"occupied":room.is_some()})
            })
            .collect()
    }

    // Новые обычные комнаты ставим на поверхности. После покупки их
    // можно переносить и под землю, если место открыто и подходит.
    fn building_choices(&self) -> impl Iterator<Item = (RoomId, &'static str)> {
        let owned = &self.village.snapshot().rooms;
        let underground = self.selected > SURFACE;
        ROOMS.into_iter().filter_map(move |(id, title, _, _)| {
            ((id == MINE) == underground && !owned.contains_key(&id)).then_some((id, title))
        })
    }

    fn menu(&self, keys: &mut Keys) -> Vec<Value> {
        let plan = self.village.snapshot();
        let slot = self.selected;
        let offer = |keys: &mut Keys, title: &str, action: Action| {
            keys.button(title, Command::Preview(action), self.preview(action).err())
        };
        if let Some(id) = occupant(plan, slot) {
            let mut actions = vec![offer(keys, "Улучшить", Action::Upgrade(id))];
            let anchored = if id == HALL {
                self.preview(Action::MoveBuilding(ANCHOR, MANOR)).err()
            } else {
                None
            };
            actions.push(keys.button("Переставить", Command::Move(id), anchored));
            if id == HALL {
                let (title, target) = if plan.buildings[&WING] == MANOR {
                    ("Выбрать башню", TOWER)
                } else {
                    ("Выбрать усадьбу", MANOR)
                };
                actions.push(offer(keys, title, Action::MoveBuilding(WING, target)));
            }
            return actions;
        }
        let p = place(slot);
        if self.locked(plan, slot) {
            return vec![offer(keys, "Открыть место", Action::Unlock(p))];
        }
        let mut actions = Vec::new();
        for (id, title) in self.building_choices() {
            actions.push(offer(keys, title, Action::Buy(id, p)));
        }
        if actions.is_empty() {
            actions.push(keys.button("К залу совета", Command::Select(1), None));
        }
        actions
    }

    fn detail(&self) -> String {
        let slot = self.selected;
        let plan = self.village.snapshot();
        if let Some(id) = occupant(plan, slot) {
            let room = &plan.rooms[&id];
            let spec = &self.rules.rooms[&id];
            let effect = &spec.levels[usize::from(room.level - 1)].effect_key;
            let mut text = format!("Место №{slot} · {effect}");
            if self
                .village
                .location(RESIDENT, self.context())
                .is_some_and(|(_, p)| p == room.place)
            {
                text.push_str("\nЗдесь работает мастер.");
            }
            if !room.invested.is_empty() {
                text.push_str(&format!("\nВложено {}", price(&room.invested)));
            }
            return text;
        }
        if self.locked(plan, slot) {
            return format!("Место №{slot} под землёй\nДоступно с 5-го уровня гильдии.");
        }
        if self.building_choices().next().is_none() {
            return format!("Место №{slot} свободно. Выберите комнату для переноса.");
        }
        if slot > SURFACE {
            return format!("Место №{slot} под землёй\nЗдесь можно построить рудник.");
        }
        format!("Место №{slot} на поверхности\nВыберите комнату для постройки.")
    }

    fn review(
        &self,
        offer: &Preview,
        keys: &mut Keys,
    ) -> Result<(String, String, Vec<Value>), String> {
        let after = offer.after();
        let name = |id| self.rules.rooms[&id].name_key.as_str();
        let slot = self.selected;
        let change = match offer.action() {
            Action::Buy(id, _) => format!(
                "Постройка на месте №{slot}\n{}",
                self.rules.rooms[&id].levels[0].effect_key
            ),
            Action::Upgrade(id) => format!(
                "{} · улучшение\nУровень {} → {}",
                name(id),
                self.village.snapshot().rooms[&id].level,
                after.rooms[&id].level
            ),
            Action::Unlock(_) => format!("Открыть место №{slot} под землёй"),
            Action::Move(id, p) => format!("{} · перенос\nМесто №{slot} → №{}", name(id), p.slot),
            Action::Swap(id, other) => format!(
                "{} → №{}\n{} → №{slot}",
                name(id),
                after.rooms[&id].place.slot,
                name(other)
            ),
            Action::MoveBuilding(WING, _) => format!(
                "{} → {}\nВсе места сохранятся.",
                layout(self.village.snapshot()),
                layout(after)
            ),
            _ => return Err(INVALID.into()),
        };
        let terms = offer.terms();
        let balance = self.budget.after(terms);
        let summary = if terms.cost.is_empty() {
            "Бесплатно. Уровни, вложения и назначения сохранятся.".into()
        } else {
            let mut text = format!("Цена · {}", price(&terms.cost));
            if terms.fame > 0 {
                text.push_str(&format!(" · +{} славы", terms.fame));
            }
            if let Ok(next) = balance {
                text.push_str(&format!("\nОстаток · {}", funds(next)));
            }
            text
        };
        let buttons = vec![
            keys.button("Подтвердить", Command::Confirm, balance.err()),
            keys.button("Отменить", Command::Cancel, None),
        ];
        Ok((change, summary, buttons))
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        if prefix.is_empty() {
            return Err(STALE.into());
        }
        let mut keys = Keys {
            prefix: prefix.to_owned(),
            serial: self.keys.serial.checked_add(1).ok_or(INVALID)?,
            ..Keys::default()
        };
        let (plan, focus) = match &self.mode {
            Mode::Review(offer) => (offer.after(), self.focus(offer)),
            _ => (self.village.snapshot(), self.selected),
        };
        let plots = self.plots(plan, focus, &mut keys);
        let (detail, summary, actions) = match &self.mode {
            Mode::Browse => {
                let fame = self.budget.fame;
                let summary = if self.budget.level() == 4 {
                    format!("Гильдия · ур. 4\nСлава за стройку {fame}/100 до ур. 5")
                } else {
                    format!("Гильдия · ур. 5\nСлава за стройку {fame}")
                };
                (self.detail(), summary, self.menu(&mut keys))
            }
            Mode::Moving(_) => (
                self.detail(),
                "Выберите свободное место для переноса или комнату для обмена.".into(),
                vec![keys.button("Отменить", Command::Cancel, None)],
            ),
            Mode::Review(offer) => self.review(offer, &mut keys)?,
        };
        let page = json!({
            "_status": self.status, "heading": layout(plan), "funds": funds(self.budget),
            "plots": plots, "detail": detail, "summary": summary, "actions": actions,
        });
        self.keys = keys;
        Ok(page)
    }
}

fn price(cost: &Cost) -> String {
    cost.iter()
        .map(|(&id, amount)| {
            let unit = if id == GOLD { "зол." } else { "дер." };
            format!("{amount} {unit}")
        })
        .collect::<Vec<_>>()
        .join(" и ")
}

fn funds(budget: Budget) -> String {
    format!(
        "Золото {} · Дерево {}",
        budget.treasury.balance().gold,
        budget.wood
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn button<'a>(page: &'a Value, title: &str) -> &'a Value {
        page["actions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|item| item["title"] == title)
            .unwrap()
    }

    fn press(demo: &mut Demo, title: &str) {
        let page = demo.view("p").unwrap();
        let item = button(&page, title);
        assert_eq!(item["enabled"], true, "{item}");
        demo.apply("p", &json!({"key":item["key"]})).unwrap();
    }

    fn select(demo: &mut Demo, slot: usize) -> Result<(), String> {
        let page = demo.view("p")?;
        demo.apply("p", &json!({"key":page["plots"][slot-1]["key"]}))
    }

    fn accept(demo: &mut Demo, title: &str) {
        press(demo, title);
        press(demo, "Подтвердить");
    }

    #[test]
    fn должен_восстановить_четыре_комнаты_без_новой_покупки() {
        let mut demo = Demo::new().unwrap();
        let page = demo.view("first").unwrap();
        let plots = page["plots"].as_array().unwrap();
        assert_eq!(plots.len(), 12);
        assert!(plots[..4].iter().all(|p| p["occupied"] == true));
        assert!(plots[4..8].iter().all(|p| p["title"] == "Свободно"));
        assert!(plots[8..].iter().all(|p| p["title"] == "Закрыто"));
        assert_eq!(demo.budget.fame, 0);
        assert!(
            demo.village
                .snapshot()
                .rooms
                .values()
                .all(|r| r.invested.is_empty())
        );
    }

    #[test]
    fn отмена_примерки_не_должна_изменить_план_или_остатки() {
        let mut demo = Demo::new().unwrap();
        let before = (demo.village.clone(), demo.budget);
        press(&mut demo, "Библиотека");
        let page = demo.view("preview").unwrap();
        assert_eq!(page["plots"][4]["art"], "study");
        assert!(
            page["plots"]
                .as_array()
                .unwrap()
                .iter()
                .all(|p| p["key"] == "")
        );
        assert_eq!(demo.village, before.0);
        assert_eq!(demo.budget, before.1);
        press(&mut demo, "Отменить");
        assert_eq!((demo.village, demo.budget), before);
    }

    #[test]
    fn должен_оплатить_постройку_и_добавить_славу_ровно_один_раз() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "Библиотека");
        let page = demo.view("confirm").unwrap();
        let action = json!({"key":button(&page, "Подтвердить")["key"]});
        demo.apply("confirm", &action).unwrap();
        assert!(demo.apply("confirm", &action).is_err());
        assert_eq!(demo.budget.treasury.balance().gold, 460);
        assert_eq!(demo.budget.wood, 330);
        assert_eq!(demo.budget.fame, 50);
        assert_eq!(occupant(demo.village.snapshot(), 5), Some(RoomId(5)));
    }

    #[test]
    fn не_должен_списать_золото_при_нехватке_древесины() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "Покои");
        let page = demo.view("p").unwrap();
        let key = &button(&page, "Подтвердить")["key"];
        demo.budget.wood = 0;
        let before = (demo.village.clone(), demo.budget);
        assert!(demo.apply("p", &json!({"key":key})).is_err());
        assert_eq!(demo.village, before.0);
        assert_eq!(demo.budget, before.1);
        let retry = demo.view("retry").unwrap();
        assert_eq!(button(&retry, "Подтвердить")["enabled"], false);
        press(&mut demo, "Отменить");
    }

    #[test]
    fn обмен_должен_переместить_мастера_вместе_с_улучшенной_кузницей() {
        let mut demo = Demo::new().unwrap();
        select(&mut demo, 4).unwrap();
        accept(&mut demo, "Улучшить");
        assert_eq!(demo.budget.fame, 30);
        let before = demo.budget;
        press(&mut demo, "Переставить");
        select(&mut demo, 2).unwrap();
        press(&mut demo, "Подтвердить");
        let plan = demo.village.snapshot();
        assert_eq!(occupant(plan, 4), Some(RoomId(2)));
        let forge = &plan.rooms[&RoomId(4)];
        assert_eq!(forge.place, place(2));
        assert_eq!(forge.level, 2);
        assert_eq!(forge.invested, Cost::from([(GOLD, 25), (WOOD, 20)]));
        assert_eq!(
            demo.village.location(RESIDENT, demo.context()),
            Some((MANOR, place(2)))
        );
        assert_eq!(demo.budget, before);
    }

    #[test]
    fn не_должен_разрешать_улучшение_выше_третьего_уровня() {
        let mut demo = Demo::new().unwrap();
        select(&mut demo, 3).unwrap();
        accept(&mut demo, "Улучшить");
        accept(&mut demo, "Улучшить");
        let page = demo.view("p").unwrap();
        assert_eq!(button(&page, "Улучшить")["enabled"], false);
        assert_eq!(demo.village.snapshot().rooms[&RoomId(3)].level, 3);
    }

    #[test]
    fn смена_плана_должна_сохранить_перенесённую_комнату_после_восстановления() {
        let mut demo = Demo::new().unwrap();
        accept(&mut demo, "Библиотека");
        press(&mut demo, "Переставить");
        select(&mut demo, 8).unwrap();
        press(&mut demo, "Подтвердить");
        let rooms = demo.village.snapshot().rooms.clone();
        select(&mut demo, 1).unwrap();
        accept(&mut demo, "Выбрать башню");
        let restored = Village::restore(demo.village.snapshot().clone(), demo.context()).unwrap();
        assert_eq!(restored.snapshot().buildings[&WING], TOWER);
        assert_eq!(restored.snapshot().rooms, rooms);
        assert_eq!(occupant(restored.snapshot(), 8), Some(RoomId(5)));
    }

    #[test]
    fn не_должен_сдвинуть_зал_совета_через_обмен() {
        let mut demo = Demo::new().unwrap();
        select(&mut demo, 1).unwrap();
        let page = demo.view("p").unwrap();
        assert_eq!(button(&page, "Переставить")["enabled"], false);
        let before = (demo.village.clone(), demo.budget);
        select(&mut demo, 2).unwrap();
        press(&mut demo, "Переставить");
        assert!(select(&mut demo, 1).is_err());
        assert_eq!((demo.village, demo.budget), before);
    }

    #[test]
    fn должен_предложить_покупку_подземного_места_после_ста_славы() {
        let mut demo = Demo::new().unwrap();
        accept(&mut demo, "Покои");
        select(&mut demo, 9).unwrap();
        assert_eq!(
            button(&demo.view("p").unwrap(), "Открыть место")["enabled"],
            false
        );
        select(&mut demo, 6).unwrap();
        accept(&mut demo, "Библиотека");
        select(&mut demo, 9).unwrap();
        press(&mut demo, "Открыть место");
        assert!(demo.village.snapshot().unlocked.is_empty());
        press(&mut demo, "Подтвердить");
        assert_eq!(
            demo.village.snapshot().unlocked,
            std::collections::BTreeSet::from([place(9)])
        );
        assert_eq!(demo.budget.fame, 100);
    }

    #[test]
    fn не_должен_перенести_рудник_на_поверхность() {
        let mut demo = Demo::new().unwrap();
        demo.budget.fame = 100;
        select(&mut demo, 10).unwrap();
        accept(&mut demo, "Открыть место");
        accept(&mut demo, "Рудник");
        let before = (demo.village.clone(), demo.budget);
        press(&mut demo, "Переставить");
        assert!(select(&mut demo, 6).is_err());
        assert_eq!((demo.village, demo.budget), before);
    }

    #[test]
    fn новый_показ_должен_отозвать_даже_неиспользованные_ключи() {
        let mut demo = Demo::new().unwrap();
        let first = demo.view("p").unwrap();
        let second = demo.view("p").unwrap();
        let stale = json!({"key":first["plots"][0]["key"]});
        assert!(demo.apply("p", &stale).is_err());
        assert_eq!(demo.selected, 5);
        demo.apply("p", &json!({"key":second["plots"][0]["key"]}))
            .unwrap();
        assert_eq!(demo.selected, 1);
    }

    #[test]
    fn не_должен_принимать_ключ_или_префикс_другого_окна() {
        let mut demo = Demo::new().unwrap();
        let other = Demo::new().unwrap().view("other").unwrap();
        let view = demo.view("p").unwrap();
        let key = &view["plots"][1]["key"];
        assert!(
            demo.apply("p", &json!({"key": other["plots"][1]["key"]}))
                .is_err()
        );
        assert!(demo.apply("other", &json!({"key":key})).is_err());
        assert_eq!(demo.selected, 5);
        demo.apply("p", &json!({"key":key})).unwrap();
    }

    #[test]
    fn не_должен_принимать_дополнительные_поля_команды() {
        let mut demo = Demo::new().unwrap();
        let view = demo.view("p").unwrap();
        let key = &view["plots"][1]["key"];
        assert!(demo.apply("p", &json!({"key":key,"gold":0})).is_err());
        assert_eq!(demo.selected, 5);
        demo.apply("p", &json!({"key":key})).unwrap();
    }
}
