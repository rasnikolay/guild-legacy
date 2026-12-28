//! Короткая память текущего сеанса. Черновики исходов не видны до commit.
use super::*;
use crate::arena::{Arena, ComparisonPreview};
use guild_systems::{formation::Slots, ids::HeroId};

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
    attempt: u64,
    last: Option<Value>,
    watched: Option<Value>,
    terminal: Option<Value>,
}
impl Memory {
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
            || row.checkpoint.order().is_some()
        {
            return None;
        }
        let roster = s.roster().ok()?;
        let render = a.view();
        let heroes = render["heroes"].as_array()?;
        if render["room"] != row.room || heroes.len() != row.member_reports.len() {
            return None;
        }
        let mut members = Vec::new();
        for (h, r) in heroes.iter().zip(&row.member_reports) {
            if h["hero_id"] != r.hero_id.get().to_string() {
                return None;
            }
            members.push(json!({"hero_id":h["hero_id"],"actor_id":h["actor_id"],"name":roster.hero(r.hero_id).ok()?.name}));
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
        let complete = row.room == 3 || !row.member_reports.first()?.won;
        let value = json!({"run_id":row.run_id.to_string(),"attempt_id":n.to_string(),"cycle":row.cycle,"battle":battle,"members":members});
        if value["battle"]["sweep_pair"]["same_plan"] == true {
            entry.watched = Some(value.clone());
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
                old.last = new.last.or(old.last.take());
                old.watched = new.watched.or(old.watched.take());
                old.terminal = new.terminal;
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
        if let Some(last) = &record.last {
            view["last_room"] = last.clone();
        }
        if let Some(w) = &record.watched {
            view["watched_room"] = w.clone();
        }
        if let Some(t) = &record.terminal
            && view["battle"]["room"] == t["battle"]["room"]
            && view["battle"]["ticks"] == t["battle"]["ticks"]
            && let Some(pair) = t["battle"].get("sweep_pair")
        {
            view["battle"]["sweep_pair"] = pair.clone();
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
