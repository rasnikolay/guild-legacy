//! Короткая память текущего сеанса. Черновики исходов не видны до commit.
use super::*;
use crate::arena::{Arena, ComparisonPreview, DecisionFacts, Secondary};
use guild_systems::{formation::Slots, ids::HeroId};

// Один контакт уже входит в blocked получателя. Здесь нет начисления.
fn guard_contact(
    facts: &DecisionFacts,
    author: HeroId,
    mut party: impl Iterator<Item = HeroId>,
    tick: u64,
    attack: Secondary,
) -> Option<Value> {
    let hit = facts.best_guard?;
    if !facts.has_secondary(attack)
        || hit.by_attack != attack
        || hit.tick > tick
        || hit.absorbed == 0
        || hit.victim_id.0 == author
        || !party.any(|id| id == hit.victim_id.0)
    {
        return None;
    }
    // В раннем зале нужен именно исходный порядок мест. Без него
    // клиент применит старый порог и примет приём за первый в наборе.
    let mut contact = json!({"secondary":facts.secondary,"best_guard":hit});
    if let Some(belt) = facts.belt {
        contact["belt"] = json!(belt);
    }
    Some(contact)
}

fn shared_charge(
    facts: &DecisionFacts,
    hero: &Value,
    author: HeroId,
    party: &[BattleReport],
    tick: u64,
) -> Option<Value> {
    let hit = facts.best_guard?;
    let victim = party.iter().find(|r| r.hero_id == hit.victim_id.0)?;
    if hero["reaction"] != "defense"
        || hero["reaction_spent"] != true
        || hit.absorbed > victim.brace_blocked
        || hit.blocked > victim.blocked
        || hit.hp_loss > victim.damage_taken
        || hit.tick >= tick
    {
        return None;
    }
    guard_contact(
        facts,
        author,
        party.iter().map(|m| m.hero_id),
        tick,
        Secondary::BraceHit,
    )
}

pub(in crate::session) struct Watch {
    key: [u8; 32],
    slots: Slots,
    items: Vec<u128>,
    hero: HeroId,
    preview: ComparisonPreview,
    preset: usize,
    source: Option<(u64, u64, u64)>,
}

impl Watch {
    pub(in crate::session) fn select(
        s: &State,
        offer: &guild_systems::drops::atlas_data::Offer,
        slots: Slots,
        hero: HeroId,
        room: u8,
        preset: usize,
    ) -> Result<Self, String> {
        let (plan, items) = crate::company::comparison::watch(s, offer, slots, hero, room, preset)?;
        let preview = plan.comparison(hero)?;
        if preview.sweep.is_none() {
            return Err(STALE.into());
        }
        Ok(Self {
            key: plan.comparison_key()?,
            slots,
            items,
            hero,
            preview,
            preset,
            source: None,
        })
    }

    fn matches(&self, s: &State, n: u64, a: &Arena) -> bool {
        s.trails.company.runs.get(&n).is_some_and(|r| {
            r.formation.slots() == self.slots
                && r.item_ids
                    .iter()
                    .map(|id| id.get())
                    .eq(self.items.iter().copied())
        }) && a.comparison_key().ok() == Some(self.key)
    }
}

#[derive(Default)]
pub(in crate::session) struct Memory {
    pub(in crate::session) watch: Option<Watch>,
    bound: BTreeMap<u64, Watch>,
    staged: BTreeMap<u64, Record>,
    confirmed: BTreeMap<u64, Record>,
}
#[derive(Default)]
struct Record {
    plans: BTreeMap<u8, [u8; 32]>,
    attempt: u64,
    last: Option<Value>,
    watched: Option<Value>,
    terminal: Option<Value>,
    // После третьего зала last уже указывает на второй. Для перехода
    // к раннему приёму оставляем один снимок первого зала до конца сеанса.
    action_room: Option<Value>,
    // Первый подтверждённый блок каждого защитника, максимум по одному на героя.
    guards: BTreeMap<HeroId, Value>,
}
impl Memory {
    // Залы хранят готовые подписи на время сеанса. Подменяем только имя
    // основателя в подтверждённых снимках, не пересчитывая факты боя.
    pub(in crate::session) fn rename_founder(&mut self, name: &str) {
        let id = guild_systems::campaign::FOUNDER.get().to_string();
        for record in self.confirmed.values_mut() {
            for room in [
                &mut record.last,
                &mut record.watched,
                &mut record.terminal,
                &mut record.action_room,
            ]
            .into_iter()
            .flatten()
            {
                if let Some(founder) = room
                    .get_mut("members")
                    .and_then(Value::as_array_mut)
                    .and_then(|rows| rows.iter_mut().find(|row| row["hero_id"] == id))
                {
                    founder["name"] = name.into();
                }
            }
        }
    }

    pub(in crate::session) fn confirmed_plan(
        &self,
        s: &State,
        key: guild_systems::grants::Key,
        slots: Slots,
        room: u8,
        attempt: Option<u64>,
    ) -> Option<[u8; 32]> {
        // Из отчёта допустима только его попытка. На обычной карте
        // берём последнюю и не подменяем отсутствующий зал более старым.
        let record = self
            .confirmed
            .iter()
            .filter(|(_, r)| attempt.is_none_or(|n| n == r.attempt))
            .filter_map(|(&id, record)| {
                let end = views::report_for(s, id)?;
                (end.attempt == record.attempt
                    && s.assignment(end.attempt) == id
                    && crate::session::atlas::Retry::capture(s, end.attempt)?.matches(key, slots))
                .then_some(record)
            })
            .max_by_key(|r| r.attempt)?;
        record.plans.get(&room).copied()
    }

    pub(in crate::session) fn bind(&mut self, s: &State) {
        let Some(mut w) = self.watch.take() else {
            return;
        };
        let Some(n) = s.active.map(|p| p.attempt) else {
            return;
        };
        if room::open(s).is_ok_and(|a| w.matches(s, n, &a)) {
            let id = s.assignment(n);
            w.source = Some((id, n, s.cycle(n)));
            self.bound.insert(id, w);
        }
    }
    pub(in crate::session) fn cancel_unbound(&mut self) {
        self.watch = None;
    }
    pub(super) fn stage(&mut self, s: &State, n: u64, row: &Row, a: &Arena) -> Option<()> {
        if row.tick != a.tick()
            || a.result().is_none()
            || s.run()?.mission.is_none()
            || !matches!(
                row.checkpoint.order(),
                None | Some(crate::arena::Order::Mining)
            )
        {
            return None;
        }
        let roster = s.roster().ok()?;
        let render = a.view();
        let heroes = render["heroes"].as_array()?;
        if render["room"] != row.room || heroes.len() != row.member_reports.len() {
            return None;
        }
        let same_checkpoint = row.checkpoint == a.checkpoint();
        let facts = if same_checkpoint
            && row
                .member_reports
                .iter()
                .any(|r| r.school_uses[0] > 0 || r.useful.brace_hit > 0)
        {
            a.decision_facts()
        } else {
            Vec::new()
        };
        let mut members = Vec::new();
        for (index, (h, r)) in heroes.iter().zip(&row.member_reports).enumerate() {
            if h["hero_id"] != r.hero_id.get().to_string() {
                return None;
            }
            // Только этот зал. Счётчики последнего боя не доказывают
            // применение в предыдущем, даже когда состав не менялся.
            let mut member = json!({
                "hero_id": h["hero_id"], "actor_id": h["actor_id"],
                "name": crate::company::identity::name(roster.hero(r.hero_id).ok()?), "room": row.room,
                "useful": r.useful, "mastery": r.mastery,
                "brace_blocked": r.brace_blocked, "blocked": r.blocked,
                "hero_hp": r.hero_hp, "damage_taken": r.damage_taken
            });
            if r.school_uses[0] > 0 {
                member["useful"]["cover"] = r.school_uses[0].into();
                member["mastery"]["cover"] = r.school_mastery[0].into();
                if facts.len() == heroes.len()
                    && let Some(contact) = guard_contact(
                        &facts[index],
                        r.hero_id,
                        row.member_reports.iter().map(|m| m.hero_id),
                        row.tick,
                        Secondary::Cover,
                    )
                {
                    member["facts"] = contact;
                }
            }
            if r.useful.brace_hit > 0
                && facts.len() == heroes.len()
                && let Some(contact) =
                    shared_charge(&facts[index], h, r.hero_id, &row.member_reports, row.tick)
            {
                member["facts"] = contact;
            }
            members.push(member);
        }
        let watched = self.bound.get(&row.run_id).filter(|w| {
            w.source == Some((row.run_id, n, row.cycle))
                && w.preview.opening.room == row.room
                && w.matches(s, n, a)
        });
        let pair = watched.and_then(|w| a.sweep_pair(w.hero)).or_else(|| {
            row.member_reports
                .iter()
                .find_map(|r| a.sweep_pair(r.hero_id))
        });
        let mut battle = json!({"room":row.room,"ticks":row.tick,"volley_hits":a.volley_hits()});
        if let Some(after) = a.volley_remaining() {
            battle["volley_remaining"] = json!(after);
        }
        if let Some(pair) = pair {
            let mut value = json!(pair);
            value["attempt_id"] = n.to_string().into();
            if let Some(w) = watched
                && w.preview.matches_sweep(&pair).is_some()
            {
                value["same_plan"] = true.into();
                value["forecast"] = json!(w.preview.sweep);
                value["watched_preset"] = w.preset.into();
            }
            battle["sweep_pair"] = value;
        }
        let entry = self.staged.entry(row.run_id).or_default();
        if entry.attempt != n {
            *entry = Record {
                attempt: n,
                ..Default::default()
            };
        }
        if row.checkpoint.order().is_none()
            && same_checkpoint
            && s.assignment(n) == row.run_id
            && s.cycle(n) == row.cycle
            && s.active
                .is_some_and(|p| p.attempt == n && p.encounter == row.room)
            && let Ok(key) = a.comparison_key()
        {
            entry.plans.insert(row.room, key);
        }
        for report in &row.member_reports {
            let Some(block) = a.brace_block(report.hero_id) else {
                continue;
            };
            if report.mastery.brace_hit > 0 && report.mastery.brace_hit <= report.useful.brace_hit {
                entry.guards.entry(report.hero_id).or_insert_with(|| json!({
                    "run_id":row.run_id.to_string(), "attempt_id":n.to_string(), "cycle":row.cycle,
                    "room":row.room, "ticks":row.tick, "hero_id":report.hero_id.get().to_string(),
                    "block":block
                }));
            }
        }
        let complete = row.room == 3 || !row.member_reports.first()?.won;
        let value = json!({"run_id":row.run_id.to_string(),"attempt_id":n.to_string(),"cycle":row.cycle,"battle":battle,"members":members});
        if value["battle"]["sweep_pair"]["same_plan"] == true {
            entry.watched = Some(value.clone());
        }
        if row.room == 1
            && !complete
            && (!entry.guards.is_empty()
                || pair.is_some()
                || members.iter().any(|m| m["facts"]["best_guard"].is_object()))
        {
            entry.action_room = Some(value.clone());
        }
        if complete {
            entry.terminal = Some(value);
        } else {
            entry.last = Some(value);
        }
        Some(())
    }
    pub(in crate::session) fn confirm(&mut self, s: &State) {
        for (id, new) in std::mem::take(&mut self.staged) {
            let old = self.confirmed.entry(id).or_default();
            if old.attempt != new.attempt {
                *old = new;
            } else {
                old.plans.extend(new.plans);
                old.last = new.last.or(old.last.take());
                old.action_room = new.action_room.or(old.action_room.take());
                old.watched = new.watched.or(old.watched.take());
                old.terminal = new.terminal;
                for (id, guard) in new.guards {
                    old.guards.entry(id).or_insert(guard);
                }
            }
        }
        self.bound.retain(|&id, w| {
            w.source
                .is_some_and(|(_, n, cycle)| s.attempt_for(id) == Some(n) && s.cycle(n) == cycle)
        });
        self.confirmed.retain(|&id, r| {
            s.attempt_for(id) == Some(r.attempt)
                || views::report_for(s, id).is_some_and(|e| e.attempt == r.attempt)
        });
    }
    pub(super) fn attach(&self, id: u64, n: u64, view: &mut Value) {
        let Some(record) = self.confirmed.get(&id).filter(|r| r.attempt == n) else {
            return;
        };
        let run = id.to_string();
        let attempt = n.to_string();
        if view.get("id").is_some_and(|v| v != &run)
            || view.get("attempt_id").is_some_and(|v| v != &attempt)
        {
            return;
        }
        let cycle = view.get("cycle").cloned();
        let matches = |entry: &&Value| {
            entry["run_id"] == run
                && entry["attempt_id"] == attempt
                && entry["cycle"].as_u64().is_some_and(|c| c > 0)
                && cycle.as_ref().is_none_or(|c| c == &entry["cycle"])
        };
        let last = record.last.as_ref().filter(matches);
        let watched = record.watched.as_ref().filter(matches);
        let terminal = record.terminal.as_ref().filter(matches).filter(|t| {
            view["id"] == t["run_id"]
                && view["attempt_id"] == t["attempt_id"]
                && view["room"] == t["battle"]["room"]
                && view["battle"]["room"] == t["battle"]["room"]
                && view["battle"]["ticks"] == t["battle"]["ticks"]
        });
        if let Some(last) = last {
            view["last_room"] = last.clone();
        }
        if let Some(w) = watched {
            view["watched_room"] = w.clone();
        }
        if let Some(t) = terminal {
            view["cycle"] = t["cycle"].clone();
            // Когда нет залпа, архив не содержит actor_id. Связать предыдущий
            // зал можно только по подтверждённому составу этой же встречи.
            if let (Some(rows), Some(observed)) =
                (view["members"].as_array_mut(), t["members"].as_array())
                && rows.len() == observed.len()
                && rows.iter().zip(observed).all(|(row, seen)| {
                    row["hero_id"].is_string()
                        && row["hero_id"] == seen["hero_id"]
                        && row["room"] == t["battle"]["room"]
                        && row["room"] == seen["room"]
                        && row.get("actor_id").is_none()
                        && seen["actor_id"].is_u64()
                })
            {
                for (row, seen) in rows.iter_mut().zip(observed) {
                    row["actor_id"] = seen["actor_id"].clone();
                }
            }
            if let Some(first) = record.action_room.as_ref().filter(matches)
                && first["cycle"] == t["cycle"]
                && first["battle"]["room"] == 1
                && t["battle"]["room"] == 3
                && ![last, watched]
                    .into_iter()
                    .flatten()
                    .any(|r| r["battle"]["room"] == 1)
            {
                view["action_room"] = first.clone();
            }
            for guard in record.guards.values().filter(matches) {
                if guard["cycle"] != t["cycle"] {
                    continue;
                }
                if let Some(owner) = view
                    .get_mut("members")
                    .and_then(Value::as_array_mut)
                    .and_then(|rows| {
                        rows.iter_mut().find(|m| {
                            m["hero_id"] == guard["hero_id"]
                                && m["actor_id"] == guard["block"]["actor_id"]
                        })
                    })
                {
                    owner["first_brace"] = guard.clone();
                }
            }
            if let Some(pair) = t["battle"].get("sweep_pair") {
                view["battle"]["sweep_pair"] = pair.clone();
            }
        }
    }
    pub(in crate::session) fn home(&self, home: &mut Value) {
        for key in ["runs", "reports"] {
            for row in home[key].as_array_mut().into_iter().flatten() {
                if let Some((id, n)) = row["id"]
                    .as_str()
                    .and_then(|v| v.parse().ok())
                    .zip(row["attempt_id"].as_str().and_then(|v| v.parse().ok()))
                {
                    self.attach(id, n, row);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn прикрытие_в_зале_должно_ссылаться_только_на_другого_участника() {
        let author = HeroId::new(2).unwrap();
        let ally = HeroId::new(1).unwrap();
        let mut facts = DecisionFacts {
            secondary: Some(Secondary::Cover),
            best_guard: Some(crate::arena::BestGuard {
                tick: 84,
                action_id: 3,
                by_action_id: 2,
                by_attack: Secondary::Cover,
                victim_id: crate::arena::Recipient(ally),
                absorbed: 2,
                blocked: 2,
                hp_loss: 4,
            }),
            ..Default::default()
        };
        let show = |f: &DecisionFacts| {
            guard_contact(f, author, [author, ally].into_iter(), 100, Secondary::Cover)
        };
        let row = show(&facts).unwrap();
        assert_eq!(row["secondary"], "cover");
        assert_eq!(row["best_guard"]["victim_id"], "1");
        assert_eq!(row["best_guard"]["tick"], 84);
        assert_eq!(row["best_guard"]["absorbed"], 2);
        for id in [author, HeroId::new(3).unwrap()] {
            facts.best_guard.as_mut().unwrap().victim_id = crate::arena::Recipient(id);
            assert!(show(&facts).is_none());
        }
    }

    #[test]
    fn передача_заряда_должна_требовать_расход_и_блок_другого_участника() {
        let author = HeroId::new(1).unwrap();
        let ally = HeroId::new(2).unwrap();
        let facts = DecisionFacts {
            secondary: Some(Secondary::BraceHit),
            best_guard: Some(crate::arena::BestGuard {
                tick: 84,
                action_id: 3,
                by_action_id: 2,
                by_attack: Secondary::BraceHit,
                victim_id: crate::arena::Recipient(ally),
                absorbed: 2,
                blocked: 2,
                hp_loss: 4,
            }),
            ..Default::default()
        };
        let victim = BattleReport {
            hero_id: ally,
            brace_blocked: 2,
            shield_bonus: 0,
            healing: Default::default(),
            won: true,
            steps: 100,
            hero_hp: 20,
            damage_taken: 10,
            blocked: 2,
            interrupted: 0,
            useful: Default::default(),
            school_uses: [0; 2],
            school_mastery: [0; 2],
            mastery: Default::default(),
        };
        let show = |spent: bool, r| {
            shared_charge(
                &facts,
                &json!({"reaction":"defense","reaction_spent":spent}),
                author,
                &[r],
                100,
            )
        };
        let shown = show(true, victim).unwrap();
        assert_eq!(shown["secondary"], "brace_hit");
        assert_eq!(shown["best_guard"]["victim_id"], "2");
        assert_eq!(shown["best_guard"]["hp_loss"], 4);
        assert!(show(false, victim).is_none());
        assert!(
            show(
                true,
                BattleReport {
                    brace_blocked: 1,
                    ..victim
                }
            )
            .is_none()
        );
    }

    #[test]
    fn личный_итог_должен_брать_цикл_только_из_подтверждённого_зала() {
        let mut memory = Memory::default();
        let battle = json!({"room":3,"ticks":201});
        let mut entry = json!({"run_id":"8","attempt_id":"81","cycle":2,"battle":battle});
        entry["battle"]["sweep_pair"] = json!({"hero_id":"3"});
        memory.confirmed.insert(
            8,
            Record {
                attempt: 81,
                terminal: Some(entry),
                ..Default::default()
            },
        );
        let original = json!({"id":"8","attempt_id":"81","room":3,"battle":battle});
        for (field, wrong) in [
            ("id", json!("9")),
            ("attempt_id", json!("82")),
            ("cycle", json!(1)),
            ("room", json!(2)),
            ("battle", json!({"room":3,"ticks":202})),
        ] {
            let mut view = original.clone();
            view[field] = wrong;
            let before = view.clone();
            memory.attach(8, 81, &mut view);
            assert_eq!(view, before);
        }
        let mut view = original;
        memory.attach(8, 81, &mut view);
        assert_eq!(view["cycle"], 2);
        assert_eq!(view["battle"]["sweep_pair"]["hero_id"], "3");
    }

    #[test]
    fn первый_блок_должен_остаться_в_своём_цикле_у_одного_участника() {
        let mut memory = Memory::default();
        let battle = json!({"room":3,"ticks":201});
        let terminal = json!({"run_id":"8","attempt_id":"81","cycle":2,"battle":battle});
        let guard = json!({"run_id":"8","attempt_id":"81","cycle":2,"room":1,"ticks":111,
            "hero_id":"1","block":{"actor_id":0,"victim_id":"2","action_id":5,"tick":76,
            "counter_id":6,"blocked_at":80,"absorbed":2}});
        let id = HeroId::new(1).unwrap();
        memory.confirmed.insert(
            8,
            Record {
                attempt: 81,
                terminal: Some(terminal),
                guards: BTreeMap::from([(id, guard.clone())]),
                ..Default::default()
            },
        );
        let mut view = json!({"id":"8","attempt_id":"81","room":3,"battle":battle,"members":[
            {"hero_id":"2","name":"А","actor_id":101},{"hero_id":"1","name":"А","actor_id":0}]});
        let mut stale = view.clone();
        stale["cycle"] = json!(3);
        memory.attach(8, 81, &mut stale);
        assert!(stale["members"][1].get("first_brace").is_none());
        memory.attach(8, 81, &mut view);
        assert_eq!(view["members"][1]["first_brace"], guard);
        assert!(view["members"][0].get("first_brace").is_none());
    }

    #[test]
    fn ранний_приём_должен_открыть_свой_зал_только_при_подтверждении_финала() {
        let mut memory = Memory::default();
        let room = |number| {
            json!({"run_id":"8","attempt_id":"81","cycle":2,
            "battle":{"room":number,"ticks":101},"members":[{"hero_id":"2","hero_hp":14}]})
        };
        memory.confirmed.insert(
            8,
            Record {
                attempt: 81,
                action_room: Some(room(1)),
                last: Some(room(2)),
                terminal: Some(room(3)),
                ..Default::default()
            },
        );
        let original = json!({"id":"8","attempt_id":"81","room":3,"battle":room(3)["battle"]});
        let mut view = original.clone();
        memory.attach(8, 81, &mut view);
        assert_eq!(view["action_room"], room(1));
        assert_eq!(view["last_room"], room(2));
        let mut stale = original.clone();
        stale["battle"]["ticks"] = 102.into();
        memory.attach(8, 81, &mut stale);
        assert!(stale.get("action_room").is_none());
        memory.confirmed.get_mut(&8).unwrap().watched = Some(room(1));
        let mut watched = original;
        memory.attach(8, 81, &mut watched);
        assert!(watched.get("action_room").is_none());
        assert_eq!(watched["watched_room"], room(1));
    }
}
