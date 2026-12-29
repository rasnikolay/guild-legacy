//! Снимки одного предложения карты. Обе примерки начинают с исходного имущества.
use super::{Formation, Locks, Roster};
use crate::arena::{Plan, Scenario};
use guild_systems::{
    campaign::{ENCOUNTERS, State},
    drops::atlas_data::{Departure, Offer},
    forge::Change,
    formation::Slots,
    ids::HeroId,
    inventory::Slot,
    loadouts::{self, Context, Preset},
};
use serde_json::{Value, json};
const STALE: &str = "Обновите маршрут, строй и выбранный зал.";

/// Только новый выбор на карте. Версия уже начатой серии принадлежит назначению.
pub(crate) fn manual_scenario(departure: Departure) -> Result<Scenario, String> {
    Ok(Scenario::for_departure(departure)?
        .with_tactics()
        .with_focused_power())
}

/// Порядок участников определяет время контактов. Места определяют приоритет цели.
pub fn orders(free: &[HeroId]) -> Vec<Slots> {
    fn extend(free: &[HeroId], slots: Slots, next: usize, rows: &mut Vec<Slots>) {
        if next == guild_systems::formation::MAX_PARTICIPANTS {
            return;
        }
        for (index, &id) in free.iter().enumerate() {
            if slots.contains(&Some(id)) || free[..index].contains(&id) {
                continue;
            }
            let mut row = slots;
            row[next] = Some(id);
            rows.push(row);
            extend(free, row, next + 1, rows);
        }
    }
    let mut rows = Vec::new();
    extend(free, Slots::default(), 0, &mut rows);
    rows
}

const PRESETS: [Preset; 2] = [Preset::First, Preset::Second];

struct Comparison<'a> {
    state: &'a State,
    scenario: Scenario,
    formation: Formation,
    roster: Roster,
    locks: Locks,
    index: usize,
    hero: HeroId,
    room: u8,
}

impl<'a> Comparison<'a> {
    fn new(
        s: &'a State,
        offer: &Offer,
        slots: Slots,
        hero: HeroId,
        room: u8,
    ) -> Result<Self, String> {
        if !(1..=ENCOUNTERS).contains(&room) || !slots.contains(&Some(hero)) {
            return Err(STALE.into());
        }
        let d = offer.select(&offer.key).ok_or(STALE)?;
        let fresh = Offer::with_training(
            "compare",
            &s.trails.history.wins,
            offer.variant,
            s.skills.guild_drill,
            s.training_busy(),
            s.skills.training,
        )?;
        if fresh.select(&fresh.key) != Some(d) {
            return Err(STALE.into());
        }
        let scenario = manual_scenario(d)?;
        let locks = s.locks()?;
        let roster = s.roster()?;
        let (formation, _) = locks.prepare(&roster, &s.inventory, slots)?;
        let index = s
            .loadouts
            .iter()
            .position(|p| p.owner() == hero)
            .ok_or(STALE)?;
        Ok(Self {
            state: s,
            scenario,
            formation,
            roster,
            locks,
            index,
            hero,
            room,
        })
    }

    fn plan(&self, draft: &State) -> Result<Plan, String> {
        let formation = &self.formation;
        let members = super::guild_members(draft, formation)?;
        let plan = Plan::with_scenario(self.scenario.clone(), self.room, 1, formation, members)?
            .with_specializations(super::specialties::choices(draft, formation)?)?
            .with_pairs(super::pairs::choices(draft, formation)?)?
            .with_reserves(super::options::reserves(draft, formation)?)?
            .with_reactions(super::options::reactions(draft, formation)?)?;
        Ok(plan)
    }

    // Обе примерки должны оставить содержимое всех слотов и остальные
    // настройки героя прежними. Активная сторона привязана к факту боя.
    fn clip_side(&self) -> Option<usize> {
        use guild_systems::skills::Secondary::{BraceHit, Sweep};
        let sets = &self.state.loadouts[self.index];
        let gear = self.state.inventory.equipped(self.hero)?;
        let choices = PRESETS.map(|p| sets.get(p).selection.secondary);
        if !matches!(
            choices,
            [Some(Sweep), Some(BraceHit)] | [Some(BraceHit), Some(Sweep)]
        ) {
            return None;
        }
        for p in PRESETS {
            let saved = sets.get(p);
            let mut expected = sets.capture_current(&saved.name, gear);
            expected.selection.secondary = saved.selection.secondary;
            if sets.mode_change(p) || &expected != saved {
                return None;
            }
        }
        choices
            .iter()
            .position(|choice| *choice == sets.selection().secondary)
    }

    fn column(&self, preset: Preset) -> Result<(State, Plan), String> {
        let s = self.state;
        let busy = self.locks.busy();
        let context = Context {
            hero: self.hero,
            generation: 0,
            revision: s.revision,
            busy_heroes: busy.heroes,
            busy_items: busy.items,
        };
        let mut draft = s.clone();
        let sets = &mut draft.loadouts[self.index];
        let preview = sets
            .preview(preset, &draft.inventory, context)
            .map_err(loadouts::message)?;
        sets.confirm(preview, &mut draft.inventory, context)
            .map_err(loadouts::message)?;
        sets.activate(preset);
        draft
            .skills
            .validate_roster(&draft.loadouts, &self.roster)?;
        let plan = self.plan(&draft)?;
        Ok((draft, plan))
    }
}

/// Номера как в Locks::prepare. Сами пять мест сверяются отдельно, включая пропуски.
pub fn watch(
    s: &State,
    offer: &Offer,
    slots: Slots,
    hero: HeroId,
    room: u8,
    preset: usize,
) -> Result<(Plan, Vec<u128>), String> {
    let preset = *PRESETS.get(preset).ok_or(STALE)?;
    let comparison = Comparison::new(s, offer, slots, hero, room)?;
    let (draft, plan) = comparison.column(preset)?;
    plan.comparison(hero)?;
    let (_, ids) = comparison
        .locks
        .prepare(&comparison.roster, &draft.inventory, slots)?;
    Ok((plan, ids.into_iter().map(|id| id.get()).collect()))
}

/// Совпадение описывает состав, а не доступность команды или последний выбор вкладки.
/// Два одинаковых набора могут совпадать одновременно.
pub(crate) fn set_row(s: &State, sets: &loadouts::Loadouts, preset: Preset) -> Value {
    let saved = sets.get(preset);
    let matches_current = s.inventory.equipped(sets.owner()).is_some_and(|gear| {
        !sets.mode_change(preset) && &sets.capture_current(&saved.name, gear) == saved
    });
    json!({
        "name": saved.name,
        "items": super::set_items(&s.inventory, saved),
        "skills": super::set_skills(saved),
        "role": saved.slots[Slot::Blade as usize].map(|_| super::identity::combat_role(saved.selection.secondary)),
        "matches_current": matches_current
    })
}

#[cfg(test)]
pub fn view(
    s: &State,
    offer: &Offer,
    slots: Slots,
    hero: HeroId,
    room: u8,
) -> Result<Value, String> {
    compared(s, offer, slots, hero, room, None)
}

// Читаем активированный набор после проверки всей примерки, включая резерв.
fn describe_choice(row: &mut Value, sets: &loadouts::Loadouts) {
    use guild_systems::skills::Secondary;
    let slots = sets.selection().slots();
    let mut active = Vec::new();
    let mut passives = Vec::new();
    for code in slots {
        let name = super::skill_name(code);
        match code {
            0 => (),
            1 => active.push(name.to_owned()),
            2 | 4 => active.push(format!("{name} при 2+ врагах")),
            3 => active.push(format!("{name} по одной цели")),
            5 => active.push(format!("{name} против одного врага")),
            6 => active.push(format!("{name} при потере от 3 здоровья")),
            7 => passives.push(format!("{name} · +1 к урону при 2+ врагах")),
            8 => passives.push(format!("{name} · +5 здоровья")),
            9 => passives.push(format!(
                "{name} · при одновременных ударах по герою −1 к остатку каждого"
            )),
            10 => passives.push(format!("{name} · +2 к урону против одного врага")),
            _ => unreachable!(),
        }
    }
    let mut automatic = if active.is_empty() {
        "Обычный удар".to_owned()
    } else {
        format!("По готовности · {}", active.join(", "))
    };
    if active.len() == 1 && slots.contains(&1) {
        automatic.push_str(", иначе обычный удар");
    }
    automatic.push_str(match sets.reserve() {
        Some(Secondary::Sweep) => ". Резерв 1 раз за зал · Размах при 2+ врагах",
        Some(Secondary::BraceHit) => ". Резерв 1 раз за зал · Защитный удар",
        _ => "",
    });
    let passive = if passives.is_empty() {
        "умение не выбрано".to_owned()
    } else {
        passives.join(". ")
    };
    row["automatic"] = automatic.into();
    row["passive"] = passive.into();
}

pub(crate) fn compared(
    s: &State,
    offer: &Offer,
    slots: Slots,
    hero: HeroId,
    room: u8,
    confirmed: Option<[u8; 32]>,
) -> Result<Value, String> {
    let comparison = Comparison::new(s, offer, slots, hero, room)?;
    let evidence = confirmed.and_then(|key| Some((key, comparison.clip_side()?)));
    let mut plans = Vec::new();
    let forecast = |draft: &State| -> Result<Value, String> {
        Ok(json!(comparison.plan(draft)?.comparison(hero)?))
    };
    let sets = PRESETS.map(|p| {
        let mut row = set_row(s, &s.loadouts[comparison.index], p);
        row["preset"] = json!(p as usize);
        row["reason"] = json!("");
        match comparison.column(p).and_then(|(draft, plan)| {
            let preview = plan.comparison(hero)?;
            super::pairs::attach_change(s, &draft, hero, &mut row)?;
            let activated = &draft.loadouts[comparison.index];
            describe_choice(&mut row, activated);
            use guild_systems::skills::{
                Branch,
                milestones::{Milestone, Progress},
            };
            if activated.selection().branch == Some(Branch::Defense) {
                let progress = Progress::for_goal(&draft, hero, Milestone::Defense)?;
                if progress.selected && progress.reached(Milestone::Defense) {
                    let reaction = activated.reaction();
                    row["defense"] = json!({
                        "reaction": super::options::reaction_id(reaction),
                        "can_share": reaction == Some(Branch::Defense)
                            && comparison.formation.participants().any(|id| id != hero)
                    });
                }
            }
            if evidence.is_some()
                && comparison
                    .formation
                    .participants()
                    .all(|id| draft.inventory.equipped(id) == s.inventory.equipped(id))
            {
                plans.push(plan);
            }
            Ok(preview)
        }) {
            Ok(value) => row["preview"] = json!(value),
            Err(e) => row["reason"] = json!(e),
        }
        row
    });
    // Обе стороны берут текущие умения. Не применяем одну из примерок к другой.
    // Подсказка для текущего строя, без применения наборов или заточки.
    let (_, personal_warnings) = super::milestones::forecast(
        s,
        &comparison.roster,
        &comparison.formation,
        &comparison.scenario,
    )?;
    let mut sharpen_options = Vec::new();
    let current = comparison.plan(s);
    let before = current
        .as_ref()
        .ok()
        .and_then(|plan| plan.comparison(hero).ok())
        .map(|preview| json!(preview));
    if let Some(before) = &before {
        for (slot, key) in [(Slot::Blade, "blade"), (Slot::Gloves, "gloves")] {
            if let Some(preview) = crate::smith::equipped_sharpen(s, hero, slot)
                && let Ok(mut row) = sharpen_preview(s, &preview, before, &forecast)
            {
                row["slot"] = json!(key);
                row["title"] = json!(crate::gear::item_title(&preview.item()));
                sharpen_options.push(row);
            }
        }
    }
    let sharpen = sharpen_options.iter().find(|row| row["slot"] == "blade");
    let mut result = json!({"personal_warnings":personal_warnings,"sharpen":sharpen,"sharpen_options":sharpen_options,"hero_id":hero.get().to_string(),"room":room,"route_id":offer.variant.route,"difficulty":offer.variant.difficulty,"sets":sets});
    if let Some(before) = before {
        result["current"] = before;
    }
    if let Some((key, active)) = evidence
        && let [left, right] = plans.as_slice()
        && current.as_ref().ok() == Some(&plans[active])
        && plans[active].comparison_key().ok() == Some(key)
        && let Ok(other) = plans[1 - active].comparison_key()
        && other != key
        && let Ok(mut clip) = left.comparison_clip(right)
    {
        clip["key"] = json!(offer.key);
        clip["slots"] =
            json!(slots.map(|id| id.map_or_else(String::new, |id| id.get().to_string())));
        result["clip"] = clip;
    }
    Ok(result)
}
fn sharpen_preview(
    s: &State,
    preview: &guild_systems::forge::Preview,
    before: &Value,
    forecast: impl Fn(&State) -> Result<Value, String>,
) -> Result<Value, String> {
    let item = preview.item();
    let id = item.id();
    let Change::Sharpen { after, cost, .. } = preview.change() else {
        return Err(STALE.into());
    };
    let balance = preview.balance_before();
    // При нехватке средств результат тоже можно примерить. Казна остаётся исходной.
    let mut draft = s.clone();
    draft.inventory.sharpen(id).map_err(|_| STALE)?;
    if draft.inventory.item(id) != Some(&after) {
        return Err(STALE.into());
    }
    let upgraded = forecast(&draft)?;
    let left = preview
        .balance_after()
        .ok()
        .map(|amount| json!({"gold":amount.gold.to_string(),"metal":amount.metal.to_string()}));
    Ok(json!({
        "balance_after":left,
        "item_id":id.get().to_string(),"level":item.level(),"next_level":after.level(),
        "gold":cost.gold,"metal":cost.metal,"affordable":preview.balance_after().is_ok(),
        "missing_gold":cost.gold.saturating_sub(balance.gold),
        "missing_metal":cost.metal.saturating_sub(balance.metal),
        "before":before,"after":upgraded
    }))
}

#[cfg(test)]
pub(crate) use tests::clip_example;

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        drops::{self, atlas_data},
        forge::{self, Action},
        loadouts::Loadout,
        skills::{Passive, Secondary, Selection},
    };
    const SOLO: Slots = [Some(FOUNDER), None, None, None, None];
    #[test]
    fn прогноз_должен_различать_перестановки_одних_участников() {
        let [a, b, c] = [3, 1, 2].map(|n| HeroId::new(n).unwrap());
        let rows = orders(&[a, b, c]);
        assert_eq!(rows.len(), 15);
        for row in [[a, b, c], [c, b, a]] {
            let [x, y, z] = row.map(Some);
            assert!(rows.contains(&[x, y, z, None, None]));
        }
        assert_eq!(orders(&[a, c]).len(), 4);
        assert!(orders(&[]).is_empty());
    }
    fn example() -> (State, Offer) {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(FOUNDER, blade.id).unwrap();
        for (p, name, a, b) in [
            (Preset::First, "Размах", Secondary::Sweep, Passive::Momentum),
            (
                Preset::Second,
                "Заслон",
                Secondary::BraceHit,
                Passive::Vigor,
            ),
        ] {
            let mut set = Loadout::capture(name, s.inventory.equipped(FOUNDER).unwrap());
            set.selection = Selection {
                belt: None,
                secondary: Some(a),
                passive: Some(b),
                branch: None,
            };
            s.loadouts[0].save(p, set, &s.inventory).unwrap();
        }
        let offer = Offer::with_training(
            "m",
            &s.trails.history.wins,
            atlas_data::get(6, 0).unwrap(),
            false,
            false,
            true,
        )
        .unwrap();
        (s, offer)
    }
    #[test]
    fn сравнение_должно_показать_все_выбранные_умения_без_скрытого_первого_удара() {
        let (s, _) = example();
        let mut sets = s.loadouts[0].clone();
        let mut saved = sets.get(Preset::First).clone();
        saved.selection = saved.selection.with_slots([3, 8, 0, 7, 2]).unwrap();
        sets.save(Preset::First, saved, &s.inventory).unwrap();
        sets.activate(Preset::First);
        let mut row = json!({});
        describe_choice(&mut row, &sets);
        assert_eq!(
            row["automatic"],
            "По готовности · Защитный удар по одной цели, Размах при 2+ врагах"
        );
        assert_eq!(
            row["passive"],
            "Стойкость · +5 здоровья. Напор · +1 к урону при 2+ врагах"
        );
    }

    #[test]
    fn подписи_должны_различать_одинаковые_роли_по_резерву_и_защите() {
        let (mut s, o) = example();
        s.progress.gain_experience(100).unwrap();
        s.skills.schools.nodes[0] = true;
        let mut first = s.loadouts[0].get(Preset::Second).clone();
        first.name = "Строй".into();
        first.selection.passive = Some(Passive::FormationGuard);
        first.reserve = Some(Secondary::Sweep);
        s.loadouts[0]
            .save(Preset::First, first, &s.inventory)
            .unwrap();
        let original = s.clone();
        let comparison = Comparison::new(&s, &o, SOLO, FOUNDER, 1).unwrap();
        let [a, b] = PRESETS.map(|p| {
            let (draft, _) = comparison.column(p).unwrap();
            let mut row = set_row(&s, &s.loadouts[0], p);
            describe_choice(&mut row, &draft.loadouts[comparison.index]);
            row
        });
        assert_eq!(a["role"], b["role"]);
        assert_eq!(
            a["automatic"],
            "По готовности · Мощный удар, Защитный удар по одной цели. Резерв 1 раз за зал · Размах при 2+ врагах"
        );
        assert_eq!(
            a["passive"],
            "Защита строя · при одновременных ударах по герою −1 к остатку каждого"
        );
        assert_eq!(
            b["automatic"],
            "По готовности · Мощный удар, Защитный удар по одной цели"
        );
        assert_eq!(b["passive"], "Стойкость · +5 здоровья");
        assert_eq!(s, original);
    }

    #[test]
    fn выбор_обороны_должен_сохраниться_в_колонках_и_учесть_одиночный_строй() {
        use guild_systems::{
            campaign::Command,
            roster::company::Change,
            skills::{Action, Branch, Plan as Skill},
        };
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for _ in 0..2 {
            s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
            for _ in 0..3 {
                s = s
                    .apply(
                        s.revision,
                        Command::Finish {
                            point: s.active.unwrap(),
                            won: true,
                            steps: 30,
                        },
                    )
                    .unwrap()
                    .unwrap();
            }
        }
        let ally = HeroId::new(2).unwrap();
        s = s
            .apply(s.revision, Command::Company(Change::Join(ally)))
            .unwrap()
            .unwrap();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.progress.gain_experience(400).unwrap();
        let selection = Selection {
            belt: None,
            secondary: Some(Secondary::BraceHit),
            passive: Some(Passive::Vigor),
            branch: None,
        };
        for (n, room) in [(1, 1), (1, 2), (1, 3), (2, 1)] {
            s.skills
                .credit(FOUNDER, n, room, [0, 0, 0, 3], selection)
                .unwrap();
        }
        s.loadouts[0].set_selection(selection);
        for (preset, name, action) in [
            (Preset::First, "А", Action::Branch(Branch::Defense)),
            (Preset::Second, "Б", Action::Reaction(Some(Branch::Defense))),
        ] {
            let plan = Skill::new(&s, &s.skills, FOUNDER, action).unwrap();
            assert!(plan.action_for(ally).is_err());
            s = s
                .apply(s.revision, Command::Skill(Box::new(plan)))
                .unwrap()
                .unwrap();
            let set = s.loadouts[0].capture_current(name, s.inventory.equipped(FOUNDER).unwrap());
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        let bytes = crate::wire::encode(&s).unwrap();
        let read = crate::wire::decode(&bytes).unwrap();
        let offer =
            super::super::targets::offer(&read, "m", atlas_data::get(0, 0).unwrap()).unwrap();
        for (slots, shared) in [
            (SOLO, false),
            ([Some(FOUNDER), None, Some(ally), None, None], true),
        ] {
            let result = view(&read, &offer, slots, FOUNDER, 1).unwrap();
            let sets = &result["sets"];
            assert_eq!(sets[0]["reason"], "");
            assert_eq!(sets[1]["reason"], "");
            assert_eq!(sets[0]["passive"], sets[1]["passive"]);
            assert_eq!(
                sets[0]["defense"],
                json!({"reaction":"none","can_share":false})
            );
            assert_eq!(
                sets[1]["defense"],
                json!({"reaction":"defense","can_share":shared})
            );
        }
        assert_eq!(crate::wire::encode(&read).unwrap(), bytes);
    }

    fn pair() -> (State, Offer, HeroId) {
        use guild_systems::{campaign::Command, roster::company::Change};
        let (s, _) = example();
        let ally = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(ally)))
            .unwrap()
            .unwrap();
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(0, 0).unwrap(), 1);
        let offer = super::super::targets::offer(&s, "m", atlas_data::get(1, 0).unwrap()).unwrap();
        (s, offer, ally)
    }

    pub(crate) fn clip_example() -> (State, Offer, Slots, [u8; 32]) {
        use guild_systems::{campaign::Command, roster::company::Change, skills};
        let apply = |s: &State, cmd| s.apply(s.revision, cmd).unwrap().unwrap();
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s = apply(&s, Command::Begin);
        for _ in 0..3 {
            s = apply(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            );
        }
        let blade = s
            .inventory
            .items()
            .find(|i| i.issued().spec == drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap()
            .id();
        s = apply(&s, Command::Equip(blade));
        let ally = HeroId::new(2).unwrap();
        s = apply(&s, Command::Company(Change::Join(ally)));
        let skill = |s: &State, action| {
            let plan = skills::Plan::new(s, &s.skills, FOUNDER, action).unwrap();
            apply(s, Command::Skill(Box::new(plan)))
        };
        s = skill(&s, skills::Action::Training);
        for (p, name, choice) in [
            (Preset::First, "А", Secondary::Sweep),
            (Preset::Second, "Б", Secondary::BraceHit),
        ] {
            s = skill(&s, skills::Action::Secondary(choice));
            let plan = loadouts::Plan::new(&s, FOUNDER, p, Some(name)).unwrap();
            s = apply(&s, Command::Loadout(Box::new(plan)));
        }
        s.validate().unwrap();
        let offer =
            super::super::targets::offer(&s, "map", atlas_data::get(3, 0).unwrap()).unwrap();
        let slots = [Some(FOUNDER), Some(ally), None, None, None];
        let key = Comparison::new(&s, &offer, slots, FOUNDER, 2)
            .unwrap()
            .plan(&s)
            .unwrap()
            .comparison_key()
            .unwrap();
        (s, offer, slots, key)
    }

    #[test]
    fn показ_набора_должен_сохранить_порядок_и_выбранный_зал() {
        let (s, o, slots, key) = clip_example();
        let before = s.clone();
        let start = std::time::Instant::now();
        let result = compared(&s, &o, slots, FOUNDER, 2, Some(key)).unwrap();
        let bytes = serde_json::to_vec(&result).unwrap().len();
        eprintln!(
            "compare_sets {bytes} bytes, including encoding {:?}",
            start.elapsed()
        );
        let clip = &result["clip"];
        assert_eq!(clip["room"], 2);
        assert_eq!(clip["key"], o.key);
        assert_eq!(clip["slots"], json!(["1", "2", "", "", ""]));
        assert_eq!(result["sets"][1]["matches_current"], true);
        for side in ["left", "right"] {
            assert_eq!(clip[side][0]["events"], json!([]));
            assert_eq!(clip[side][87]["tick"], 87);
        }
        assert_eq!(s, before);
    }

    #[test]
    fn показ_набора_должен_уступить_прогнозу_после_заточки_напарника() {
        let (mut s, o, slots, key) = clip_example();
        let blade = s
            .inventory
            .equipped(slots[1].unwrap())
            .unwrap()
            .items()
            .next()
            .unwrap()
            .id();
        s.inventory.sharpen(blade).unwrap();
        let result = compared(&s, &o, slots, FOUNDER, 2, Some(key)).unwrap();
        assert!(result.get("clip").is_none());
        assert_eq!(result, view(&s, &o, slots, FOUNDER, 2).unwrap());
    }

    #[test]
    fn показ_набора_должен_исключать_разные_пассивные_умения() {
        let (mut s, o) = example();
        s.loadouts[0].activate(Preset::First);
        assert!(
            Comparison::new(&s, &o, SOLO, FOUNDER, 1)
                .unwrap()
                .clip_side()
                .is_none()
        );
    }

    #[test]
    fn новый_прогноз_должен_совпасть_с_одним_контактом_и_отдельным_зачётом_размаха() {
        use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let gloves = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        s.inventory.equip(FOUNDER, gloves.id).unwrap();
        s.skills.training = true;
        let selection = Selection::from_ids([1, 0, 0]).unwrap();
        s.loadouts[0].set_selection(selection);
        let offer =
            super::super::targets::offer(&s, "map", atlas_data::get(0, 0).unwrap()).unwrap();
        let preview = Comparison::new(&s, &offer, SOLO, FOUNDER, 1).unwrap();
        let plan = preview.plan(&s).unwrap();
        let expected = plan.comparison(FOUNDER).unwrap();
        let first = crate::arena::advance(&plan, plan.start().unwrap(), 17)
            .unwrap()
            .state;
        let remaining = first.volley_remaining().unwrap();
        assert_eq!(json!(expected.opening)["remaining"], json!(remaining));
        assert_eq!(remaining.iter().map(|r| r.hp).collect::<Vec<_>>(), [18, 8]);
        assert_eq!(first.volley_hits().len(), 1);
        assert_eq!(first.volley_hits()[0].victim_id, 2);
        assert_eq!(first.useful_actions().power_strike, 1);
        assert_eq!(first.useful_actions().sweep, 0);
        let second = crate::arena::advance(&plan, first, 60).unwrap().state;
        let hits = second.sweep_pair(FOUNDER).unwrap().hits;
        assert_ne!(hits[0].victim_id, hits[1].victim_id);
        assert_eq!(hits[0].action_id, hits[1].action_id);
        assert_eq!(second.useful_actions().sweep, 1);
        let end = crate::arena::advance(&plan, second, 2000)
            .unwrap()
            .result
            .unwrap();
        assert_eq!(end.hero_id, FOUNDER);
        assert_eq!(end.mastery.sweep, 1);
        let mut book = s.skills.clone();
        let credit = |book: &mut guild_systems::skills::Book| {
            book.credit(FOUNDER, 1, 1, end.useful.counts(), selection)
                .unwrap()
        };
        assert!(credit(&mut book));
        assert!(!credit(&mut book));
        assert_eq!(book.record(FOUNDER).mastery[2], 1);
    }

    #[test]
    fn старый_план_должен_сохранить_обе_цели_при_повторной_примерке() {
        let (s, o) = example();
        let mut legacy = Comparison::new(&s, &o, SOLO, FOUNDER, 1).unwrap();
        legacy.scenario = Scenario::for_departure(o.select(&o.key).unwrap())
            .unwrap()
            .with_tactics();
        let (_, prior) = legacy.column(Preset::First).unwrap();
        let (fresh, _) = watch(&s, &o, SOLO, FOUNDER, 1, 0).unwrap();
        for (plan, hp, contacts) in [(&prior, [24, 24], 2), (&fresh, [24, 40], 1)] {
            let comparison = plan.comparison(FOUNDER).unwrap();
            let battle = crate::arena::advance(plan, plan.start().unwrap(), 17)
                .unwrap()
                .state;
            let left = battle.volley_remaining().unwrap();
            assert_eq!(json!(comparison.opening)["remaining"], json!(left));
            assert_eq!([left[0].hp, left[1].hp], hp);
            assert_eq!(battle.volley_hits().len(), contacts);
        }
    }

    #[test]
    fn привязка_должна_брать_вещи_колонки_и_места_всего_отряда() {
        use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
        let (mut s, o, ally) = pair();
        let blade = |s: &State, hero| {
            s.inventory
                .equipped(hero)
                .unwrap()
                .get(Slot::Blade)
                .unwrap()
                .id()
                .get()
        };
        let selected = blade(&s, FOUNDER);
        let other = blade(&s, ally);
        let gloves = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                quality: Quality::Green,
                base: 3,
                property: None,
            })
            .unwrap();
        s.inventory.equip(ally, gloves.id).unwrap();
        let duplicate = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(FOUNDER, duplicate.id).unwrap();
        let before = s.clone();
        let mut slots = SOLO;
        slots[2] = Some(ally);
        let (plan, ids) = watch(&s, &o, slots, FOUNDER, 1, 0).unwrap();
        assert_eq!(ids, [selected, other, gloves.id.get()]);
        let view = view(&s, &o, slots, FOUNDER, 1).unwrap();
        assert_eq!(
            json!(plan.comparison(FOUNDER).unwrap()),
            view["sets"][0]["preview"]
        );
        let (second, _) = watch(&s, &o, slots, FOUNDER, 1, 1).unwrap();
        assert_ne!(plan, second);
        assert_eq!(
            json!(second.comparison(FOUNDER).unwrap()),
            view["sets"][1]["preview"]
        );
        slots.swap(0, 2);
        let (swapped, ids) = watch(&s, &o, slots, FOUNDER, 1, 0).unwrap();
        assert_ne!(plan, swapped);
        assert_eq!(ids, [other, gloves.id.get(), selected]);
        assert_eq!(s, before);
    }

    #[test]
    fn привязка_должна_различать_равноценные_вещи_спутника() {
        let (mut s, o, ally) = pair();
        let mut slots = SOLO;
        slots[2] = Some(ally);
        let mut equip = || {
            let item = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::MIN))
                .unwrap();
            s.inventory.equip(ally, item.id).unwrap();
            watch(&s, &o, slots, FOUNDER, 1, 0).unwrap()
        };
        let (plan, ids) = equip();
        let (replacement, changed) = equip();
        assert_eq!(
            json!(plan.comparison(FOUNDER).unwrap()),
            json!(replacement.comparison(FOUNDER).unwrap())
        );
        assert_ne!(plan, replacement);
        assert_eq!(ids[0], changed[0]);
        assert_ne!(ids[1], changed[1]);
    }

    #[test]
    fn привязка_не_должна_подставлять_соседнюю_колонку() {
        let (mut s, o) = example();
        s.loadouts[0]
            .save(Preset::Second, Loadout::empty("Другой"), &s.inventory)
            .unwrap();
        assert!(watch(&s, &o, SOLO, FOUNDER, 2, 0).is_ok());
        for index in [1, 2, usize::MAX] {
            assert!(watch(&s, &o, SOLO, FOUNDER, 2, index).is_err());
        }
    }

    #[test]
    fn перестановка_должна_убрать_прогноз_второго_удара_из_сравнения() {
        let (s, o, ally) = pair();
        let mut slots = SOLO;
        slots[2] = Some(ally);
        let lead = view(&s, &o, slots, FOUNDER, 1).unwrap();
        let hit = &lead["sets"][0]["preview"]["sweep"];
        assert_eq!(hit["hero_id"], FOUNDER.get().to_string());
        assert_eq!(hit["tick"], 76);
        assert_eq!(hit["hits"][1]["hp"], 3);
        assert!(lead["sets"][1]["preview"].get("sweep").is_none());
        slots.swap(0, 2);
        let back = view(&s, &o, slots, FOUNDER, 1).unwrap();
        for i in 0..2 {
            let p = &back["sets"][i]["preview"];
            assert_eq!(p["opening"]["targets"], 2);
            assert_eq!(p["max_hp"], [30, 35][i]);
            assert!(p.get("sweep").is_none());
        }
    }

    #[test]
    fn одна_оставшаяся_цель_должна_исключить_размах_без_ранней_победы() {
        let (mut s, o, ally) = pair();
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(ally, blade.id).unwrap();
        let mut slots = SOLO;
        slots[1] = Some(ally);
        let v = view(&s, &o, slots, FOUNDER, 1).unwrap();
        assert_eq!(
            v["sets"][0]["preview"]["secondary_excluded"],
            "single_target"
        );
        for i in 0..2 {
            let p = &v["sets"][i]["preview"];
            assert_eq!(p["opening"]["targets"], 1);
            assert_eq!(p["early_win"], false);
            let (plan, _) = watch(&s, &o, slots, FOUNDER, 1, i).unwrap();
            let battle = crate::arena::advance(&plan, plan.start().unwrap(), 21)
                .unwrap()
                .state;
            assert_eq!(
                p["opening"]["remaining"],
                json!(battle.volley_remaining().unwrap())
            );
            assert!(battle.result().is_none());
            assert!(p.get("sweep").is_none());
        }
    }

    fn workshop(gold: u64, metal: u64) -> (State, Offer, Slots) {
        use guild_systems::treasury::{Amount, Treasury};
        let (mut s, offer) = example();
        let ally = HeroId::new(2).unwrap();
        s = s
            .apply(
                s.revision,
                guild_systems::campaign::Command::Company(
                    guild_systems::roster::company::Change::Join(ally),
                ),
            )
            .unwrap()
            .unwrap();
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::new(6).unwrap()))
            .unwrap();
        s.inventory.equip(ally, blade.id).unwrap();
        s.treasury = Treasury::from_validated(Amount { gold, metal }, 1);
        let mut slots = SOLO;
        slots[1] = Some(ally);
        (s, offer, slots)
    }

    #[test]
    fn предупреждение_должно_учитывать_текущий_приём_вне_примерок() {
        use guild_systems::{campaign::Command, roster::company::Change};
        let (mut s, o) = example();
        let mut slots = SOLO;
        for (n, slot) in [(2, 1), (3, 4)] {
            let hero = HeroId::new(n).unwrap();
            s = s
                .apply(s.revision, Command::Company(Change::Join(hero)))
                .unwrap()
                .unwrap();
            slots[slot] = Some(hero);
            let blade = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::MIN))
                .unwrap();
            s.inventory.equip(hero, blade.id).unwrap();
        }
        // На пути с пятью целями три одиночных удара уже не исключают Размах.
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        assert_eq!(
            view(&s, &o, slots, FOUNDER, 3).unwrap()["personal_warnings"],
            json!([])
        );
        s.loadouts[0].set_selection(Selection::default());
        for r in [0, 1] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(r, 0).unwrap(), 1);
        }
        let o = super::super::targets::offer(&s, "map", atlas_data::get(7, 0).unwrap()).unwrap();
        let compare = |state: &State| view(state, &o, slots, FOUNDER, 3).unwrap();
        assert_eq!(compare(&s)["personal_warnings"], json!([]));
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        let before = s.clone();
        let result = compare(&s);
        assert_eq!(result["personal_warnings"][0]["id"], "assault");
        assert_eq!(result["personal_warnings"][0]["missing_uses"], 12);
        assert_eq!(result["sets"][1]["reason"], "");
        assert_eq!(s, before);
    }

    #[test]
    fn примерка_должна_совпасть_с_оплатой_и_пересчитаться_при_замене() {
        let (mut s, o, slots) = workshop(3, 2);
        let replacement = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::new(2).unwrap()))
            .unwrap();
        let original = s.clone();
        let preview =
            |state: &State| view(state, &o, slots, FOUNDER, 3).unwrap()["sharpen"].clone();
        let q = preview(&s);
        assert_eq!(
            (q["gold"].as_u64(), q["metal"].as_u64()),
            (Some(3), Some(2))
        );
        assert_eq!(q["affordable"], true);
        for (stage, shield) in [("before", 2), ("after", 0)] {
            let opening = &q[stage]["opening"];
            assert_eq!(opening["shield"], shield);
            assert_eq!(opening["remaining"][0]["hp"], 32);
        }
        assert_eq!(s, original);
        assert_eq!(preview(&s), q);
        let id = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id();
        assert_eq!(q["item_id"], id.get().to_string());
        let ticket =
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap();
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &ticket).unwrap();
        assert_eq!(preview(&s)["before"], q["after"]);
        s.inventory.equip(FOUNDER, replacement.id).unwrap();
        let changed = preview(&s);
        assert_eq!(changed["item_id"], replacement.id.get().to_string());
        assert_eq!(changed["before"]["opening"], q["before"]["opening"]);
        assert_eq!(changed["before"]["shielded"], 12);
        assert_eq!(
            s.treasury.balance(),
            guild_systems::treasury::Amount { gold: 0, metal: 0 }
        );
    }

    #[test]
    fn нехватка_металла_должна_оставить_прогноз_без_разрешения_на_оплату() {
        let (s, o, slots) = workshop(3, 1);
        let q = &view(&s, &o, slots, FOUNDER, 3).unwrap()["sharpen"];
        assert_eq!(q["affordable"], false);
        assert_eq!(q["missing_gold"], 0);
        assert_eq!(q["missing_metal"], 1);
        assert_eq!(q["after"]["opening"]["shield"], 0);
    }

    #[test]
    fn один_клинок_должен_дать_два_прогноза_без_смены_набора() {
        let (s, o) = example();
        let before = s.clone();
        let v = view(&s, &o, SOLO, FOUNDER, 1).unwrap();
        for (i, h, max, damage) in [
            (0usize, 27, 30, json!([12, 6])),
            (1, 34, 35, json!([11, 0])),
        ] {
            let p = &v["sets"][i]["preview"];
            assert_eq!(p["max_hp"], max);
            assert_eq!(p["exchange"]["hp_after_volley"], 24);
            assert_eq!(p["exchange"]["second_hp_after_volley"], 40);
            assert_eq!(p["exchange"]["damage"], damage);
            assert_eq!(p["exchange"]["hp_after_pair"], h);
        }
        assert_eq!(s, before);
    }
    #[test]
    fn отметка_набора_должна_измениться_только_после_подтверждения() {
        let (mut s, offer) = example();
        s.loadouts[0].activate(Preset::First);
        let check = |s: &State, active: usize| {
            let v = view(s, &offer, SOLO, FOUNDER, 1).unwrap();
            let rows = &v["sets"];
            assert_eq!(rows[0]["items"], rows[1]["items"]);
            for (i, id) in ["sweeper", "defender"].into_iter().enumerate() {
                assert_eq!(rows[i]["role"]["id"], id);
                assert_eq!(rows[i]["matches_current"], i == active);
            }
        };
        let before = s.clone();
        check(&s, 0);
        let plan = || loadouts::Plan::new(&s, FOUNDER, Preset::Second, None).unwrap();
        drop(plan());
        check(&s, 0);
        assert_eq!(before, s);
        let plan = plan();
        assert!(plan.apply(&mut s).unwrap());
        check(&s, 1);
        assert_eq!(before.treasury, s.treasury);
        assert_eq!(before.inventory, s.inventory);
    }

    #[test]
    fn совпадение_должно_учесть_режим_при_одинаковых_вещах_и_умениях() {
        let (mut s, _) = example();
        let mut twin = s.loadouts[0].get(Preset::First).clone();
        twin.name = "Б".into();
        s.loadouts[0]
            .save(Preset::Second, twin, &s.inventory)
            .unwrap();
        s.loadouts[0].activate(Preset::First);
        let flags = |s: &State| {
            PRESETS.map(|p| {
                set_row(s, &s.loadouts[0], p)["matches_current"]
                    .as_bool()
                    .unwrap()
            })
        };
        assert_eq!(flags(&s), [true, true]);
        s.loadouts[0].restore_pairs([1, 1, 2]).unwrap();
        assert_eq!(flags(&s), [true, false]);
    }

    #[test]
    fn пустой_набор_не_должен_мешать_первому() {
        let (mut s, o) = example();
        s.loadouts[0]
            .save(Preset::Second, Loadout::empty("Другой"), &s.inventory)
            .unwrap();
        let v = view(&s, &o, SOLO, FOUNDER, 2).unwrap();
        assert!(v["sets"][0]["preview"].is_object());
        assert!(v["sets"][0]["preview"].get("exchange").is_none());
        assert_eq!(v["sets"][1]["matches_current"], false);
        assert_eq!(v["sets"][1]["role"], Value::Null);
        assert_ne!(v["sets"][1]["reason"], "");
        assert!(v["sets"][1].get("preview").is_none());
    }
    #[test]
    fn закрытый_путь_не_должен_принять_прежний_ключ() {
        let (mut s, o) = example();
        s.skills.training = false;
        assert!(view(&s, &o, SOLO, FOUNDER, 1).is_err());
    }

    #[test]
    fn примерка_перчаток_должна_учесть_точный_номер_и_число_участников() {
        use guild_systems::{
            campaign::Command,
            inventory::{ItemDef, ItemSpec, Quality},
            roster::company::Change,
            treasury::{Amount, Treasury},
        };
        let (mut s, _) = example();
        let second = HeroId::new(2).unwrap();
        let third = HeroId::new(3).unwrap();
        for id in [second, third] {
            s = s
                .apply(s.revision, Command::Company(Change::Join(id)))
                .unwrap()
                .unwrap();
        }
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(0, 0).unwrap(), 1);
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(4, 0).unwrap(), 1);
        s.treasury = Treasury::from_validated(Amount { gold: 12, metal: 2 }, 1);
        let mut slots = SOLO;
        slots[2] = Some(second);
        slots[4] = Some(third);
        let read = |s: &State, slots, difficulty| {
            let o = super::super::targets::offer(s, "m", atlas_data::get(4, difficulty).unwrap())
                .unwrap();
            view(s, &o, slots, FOUNDER, 1).unwrap()
        };
        let hp = |v: &Value| {
            let r = &v["opening"]["remaining"];
            json!([r[0]["hp"], r[1]["hp"]])
        };
        let gloves = ItemSpec {
            def: ItemDef::Gloves,
            base: 3,
            quality: Quality::Green,
            property: None,
        };
        let green = s.inventory.issue(gloves).unwrap();
        s.inventory.equip(FOUNDER, green.id).unwrap();
        let before = s.clone();
        let v = read(&s, slots, 1);
        assert_eq!(v["sharpen"], v["sharpen_options"][0]);
        let row = &v["sharpen_options"][1];
        assert_eq!(row["slot"], "gloves");
        assert_eq!(row["item_id"], green.id.get().to_string());
        assert_eq!(row["balance_after"], json!({"gold":"9","metal":"0"}));
        assert_eq!(hp(&row["before"]), json!([1, 39]));
        assert_eq!(hp(&row["after"]), json!([0, 39]));
        assert_eq!(
            row["before"]["opening"]["first_exchange"]["remaining"][0]["hp"],
            13
        );
        assert_eq!(s, before);
        let mut two = slots;
        two[4] = None;
        assert_eq!(hp(&read(&s, two, 0)["sharpen"]["before"]), json!([0, 31]));
        let blue = s
            .inventory
            .issue(ItemSpec {
                base: 4,
                quality: Quality::Blue,
                ..gloves
            })
            .unwrap();
        s.inventory.equip(FOUNDER, blue.id).unwrap();
        let fresh = read(&s, slots, 1);
        let current = &fresh["sharpen_options"][1];
        assert_eq!(current["item_id"], blue.id.get().to_string());
        assert_eq!(hp(&current["before"]), hp(&row["after"]));
    }
}
