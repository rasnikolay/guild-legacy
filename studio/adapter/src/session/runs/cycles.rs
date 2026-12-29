//! Один отсчёт на окно. У группы свой темп, личные зачёты и число
//! полностью оплаченных циклов. Утрата наблюдения не отменяет выплату.
use super::*;
use crate::arena::scheduler::batch::Activity;
use crate::{arena::Plan, company};
use guild_systems::{
    campaign::measure::{Personal, Sample},
    formation::Formation,
    ids::HeroId,
    treasury::Amount,
};

#[derive(Default)]
pub(in crate::session) struct Time {
    elapsed: u64,
    activity: BTreeMap<u64, Activity>,
}
impl Time {
    pub(super) fn add<'a>(&mut self, s: &State, units: u64, rows: impl Iterator<Item = &'a Row>) {
        self.elapsed = self.elapsed.saturating_add(units);
        for row in rows {
            if !s.trails.company.samples.contains_key(&row.run_id)
                || s.trails.company.bonuses.contains_key(&row.run_id)
            {
                continue;
            }
            // Переход между залами останавливает расчёт, но не меняет выбор игрока.
            let paused = row.pause_window_units != 0
                && s.attempt_for(row.run_id)
                    .and_then(|n| s.context(n))
                    .is_some_and(|c| c.playback.paused);
            let d = row.activity(paused);
            let value = self.activity.entry(row.run_id).or_default();
            value.active_units += d.active_units;
            value.paused_units += d.paused_units;
        }
    }
    pub(super) fn apply(&self, s: &mut State) {
        if s.trails.company.samples.is_empty() {
            return;
        }
        let windows: Vec<_> = s
            .run_ids()
            .into_iter()
            .filter_map(|n| {
                s.trails
                    .company
                    .samples
                    .get(&s.assignment(n))
                    .map(|a| a.window)
            })
            .collect();
        for (id, a) in &mut s.trails.company.samples {
            if windows.contains(&a.window) {
                a.elapsed = a.elapsed.saturating_add(self.elapsed);
            }
            if let Some(d) = self.activity.get(id) {
                a.active = a
                    .active
                    .saturating_add(u64::try_from(d.active_units).unwrap_or(u64::MAX));
                a.paused = a
                    .paused
                    .and_then(|p| p.checked_add(d.paused_units.try_into().ok()?));
            }
        }
    }
}

// Только новая ручная отправка. Повтор наследует номер наблюдения.
pub(in crate::session) fn start(before: &State, s: &mut State) -> Result<(), String> {
    let Some(n) = s.active.map(|p| p.attempt) else {
        return Ok(());
    };
    if n <= before.sequence()
        || s.assignment(n) != n
        || s.run().is_none_or(|r| r.mission.is_none())
        || crate::session::orders::choice(s, n)?.is_some()
    {
        return Ok(());
    }
    let arena = room::open(s)?;
    let key = arena.comparison_key()?;
    let grant = s.context(n).ok_or(STALE)?.key;
    let f = &s.run().ok_or(STALE)?.formation;
    let slots = f.slots().map(|id| id.map_or(0, HeroId::get));
    let members = vec![Personal::default(); f.participants().count()];
    let window = s
        .trails
        .company
        .samples
        .iter()
        .find(|(id, a)| a.elapsed == 0 && s.attempt_for(**id).is_some())
        .map_or(n, |(_, a)| a.window);
    let active: Vec<_> = s.run_ids().into_iter().map(|id| s.assignment(id)).collect();
    let rows = &mut s.trails.company.samples;
    if rows.len() >= 3
        && let Some(old) = rows.keys().copied().find(|id| !active.contains(id))
    {
        rows.remove(&old);
    }
    rows.insert(
        n,
        Sample {
            window,
            paused: Some(0),
            key,
            slots,
            members,
            grant: (grant.route, grant.difficulty, grant.version),
            ..Default::default()
        },
    );
    Ok(())
}

fn counts(s: &State, id: HeroId) -> [u64; 7] {
    let [a, b, c, d] = s.skills.record(id).mastery;
    let [e, f] = s.skills.schools.uses(id);
    [a, b, c, d, e, f, s.skills.support.healing(id).mastery]
}

pub(super) struct Room {
    money: Amount,
    before: Vec<(u64, [u64; 7])>,
}
impl Room {
    pub(super) fn take(s: &State, row: &Row, live: &Live) -> Option<Self> {
        let a = s.trails.company.samples.get(&row.run_id)?;
        if a.rooms + 1 != row.room
            || a.wins + 1 != row.cycle
            || a.key != live.fleet.get(row.run_id)?.comparison_key().ok()?
        {
            return None;
        }
        let roster = s.roster().ok()?;
        let before = row
            .member_reports
            .iter()
            .map(|r| {
                Some((
                    roster.hero(r.hero_id).ok()?.progress.total_experience(),
                    counts(s, r.hero_id),
                ))
            })
            .collect::<Option<_>>()?;
        Some(Self {
            money: s.treasury.balance(),
            before,
        })
    }
    pub(super) fn record(self, s: &State, row: &Row, a: &mut Sample) -> Option<()> {
        let complete = !row.member_reports.first()?.won || row.room == 3;
        let grant = if complete {
            s.trails.history.last_grant
        } else {
            None
        };
        let xp = grant.map_or(0, |g| g.xp);
        let roster = s.roster().ok()?;
        if a.members.len() != row.member_reports.len() {
            return None;
        }
        for ((p, (old, base)), r) in a
            .members
            .iter_mut()
            .zip(self.before)
            .zip(&row.member_reports)
        {
            let id = r.hero_id;
            if roster
                .hero(id)
                .ok()?
                .progress
                .total_experience()
                .checked_sub(old)?
                != xp
            {
                return None;
            }
            let [b, power, sw, br] = r.mastery.counts();
            let [cover, sunder] = r.school_mastery;
            let delta = [b, power, sw, br, cover, sunder, r.healing.mastery];
            for (i, total) in counts(s, id).into_iter().enumerate() {
                let gain = total.checked_sub(base[i])?;
                if gain != u64::from(delta[i]) {
                    return None;
                }
                p.pending[i] = p.pending[i].checked_add(gain)?;
                if complete {
                    p.earned[i] = p.earned[i].checked_add(std::mem::take(&mut p.pending[i]))?;
                }
            }
        }
        a.pending_ticks = a.pending_ticks.checked_add(row.tick)?;
        if !complete {
            a.rooms += 1;
            return Some(());
        }
        let balance = s.treasury.balance();
        let gold = balance.gold.checked_sub(self.money.gold)?;
        if grant.map_or(0, |g| g.gold) != gold || grant.is_some() != row.member_reports[0].won {
            return None;
        }
        a.gold = a.gold.checked_add(gold)?;
        a.metal = a
            .metal
            .checked_add(balance.metal.checked_sub(self.money.metal)?)?;
        a.xp = a.xp.checked_add(xp)?;
        a.ticks = a.ticks.checked_add(std::mem::take(&mut a.pending_ticks))?;
        a.rooms = 0;
        if grant.is_some() {
            a.wins += 1
        } else {
            a.losses += 1
        }
        Some(())
    }
}

pub(in crate::session) fn current(
    s: &State,
    scenario: crate::arena::Scenario,
    f: &Formation,
) -> Result<[u8; 32], String> {
    let members = company::guild_members(s, f)?;
    Plan::with_scenario(scenario, 1, 17, f, members)?
        .with_specializations(company::specialties::choices(s, f)?)?
        .with_pairs(company::pairs::choices(s, f)?)?
        .with_reserves(company::options::reserves(s, f)?)?
        .with_reactions(company::options::reactions(s, f)?)?
        .comparison_key()
}

fn group(s: &State, a: &Sample) -> Result<Value, String> {
    let roster = s.roster()?;
    let mut names = vec![];
    let mut members = vec![];
    for (id, p) in a.slots.iter().filter(|&&id| id != 0).zip(&a.members) {
        let who = roster
            .hero(HeroId::new(*id).ok_or(STALE)?)
            .map_err(|_| STALE)?;
        let name = crate::company::identity::name(who);
        names.push(name);
        let [basic, power, sweep, brace, cover, sunder, mend] = p.earned.map(|v| v.to_string());
        members.push(json!({"hero_id":id.to_string(),"name":name,"xp":a.xp.to_string(),
        "mastery":{"basic":basic,"power_strike":power,"sweep":sweep,"brace_hit":brace,"cover":cover,"sunder":sunder,"mend":mend}}));
    }
    let mut group = json!({"title":names.join(", "),"slots":a.slots.map(|id| if id==0{String::new()}else{id.to_string()}),"elapsed_units":a.elapsed.to_string(),"active_units":a.active.to_string(),"steps":a.ticks.to_string(),"cycles":(a.wins+a.losses).to_string(),"wins":a.wins.to_string(),"losses":a.losses.to_string(),"gold":a.gold.to_string(),"metal":a.metal.to_string(),"loot":a.wins.to_string(),"members":members});
    attach_activity(s, a, &mut group);
    Ok(group)
}

fn attach_activity(s: &State, a: &Sample, group: &mut Value) {
    if let Some(p) = a.paused
        && !s
            .trails
            .company
            .samples
            .iter()
            .any(|(id, b)| b.window == a.window && s.attempt_for(*id).is_some())
        && let Some(other) = (Activity {
            active_units: a.active.into(),
            paused_units: p.into(),
        })
        .idle_units(a.elapsed.into())
    {
        group["activity"] = json!({"active_units":a.active.to_string(),"paused_units":p.to_string(),"other_units":other.to_string()});
    }
}

// У отчёта свой номер назначения. Похожий строй или свежее наблюдение
// на карте не заменяют утраченное время уже оплаченного похода.
pub(in crate::session) fn timing(s: &State, n: u64) -> Option<Value> {
    let c = &s.trails.company;
    let id = s.assignment(n);
    let a = c.samples.get(&id)?;
    let end = views::report_for(s, id)?;
    if end.attempt != n
        || s.attempt_for(id).is_some()
        || crate::session::orders::choice(s, n).ok()?.is_some()
        || a.rooms != 0
        || a.pending_ticks != 0
        || a.members.iter().any(|m| m.pending != [0; 7])
        || a.window == 0
        || a.window > id
        || a.ticks == 0
        || a.ticks > a.active
        || a.active > a.elapsed
        || a.paused? > a.elapsed - a.active
    {
        return None;
    }
    let (key, team, grant) = if s.last.as_ref() == Some(end) {
        (
            s.trails.last_key()?,
            &c.last_team.as_ref()?.0,
            s.trails.history.last_grant,
        )
    } else {
        let row = c.previous.iter().find(|row| row.end.attempt == n)?;
        (row.key, &row.team.0, row.grant)
    };
    let slots = team.slots();
    if a.grant != (key.route, key.difficulty, key.version)
        || s.target_departure(n)?.key != key
        || a.slots != slots.map(|h| h.map_or(0, HeroId::get))
        || a.members.len() != team.participants().count()
        || a.losses != u64::from(end.reward.is_none())
        || grant.map(|g| (g.key, g.item_id)) != end.reward.map(|item| (key, item.id))
    {
        return None;
    }
    let cycles = a.wins.checked_add(a.losses)?;
    if cycles == 0 || a.ticks < end.steps || (cycles == 1 && a.ticks != end.steps) {
        return None;
    }
    if let Some(order) = c.series.orders.get(&n) {
        order.halt?;
        let income = order.income.snapshot();
        if income.campaign != Some(s.campaign)
            || income.slots != slots
            || (
                income.wins,
                income.losses,
                income.gold,
                income.metal.checked_add(s.circle.series_income(id))?,
                income.xp,
            ) != (a.wins, a.losses, a.gold, a.metal, a.xp)
            || end
                .reward
                .is_some_and(|item| income.recent_ids.last() != Some(&item.id))
        {
            return None;
        }
    } else {
        let (gold, metal, xp) = if let Some(g) = grant {
            let item = end.reward?;
            let auto = match s.sort_history.entry(item.id) {
                Some(e) if e.receipt.item.issued() == item => e.receipt.metal.get(),
                Some(_) => return None,
                None => 0,
            };
            (
                g.gold,
                g.metal.checked_add(auto)?.checked_add(s.circle.payout(n))?,
                g.xp,
            )
        } else {
            (0, 0, 0)
        };
        if cycles != 1 || (a.gold, a.metal, a.xp) != (gold, metal, xp) {
            return None;
        }
    }
    let mut result = json!({"active_units":a.active.to_string(),"steps":a.ticks.to_string(),"cycles":cycles.to_string()});
    // Время всего окна продолжает расти после возвращения этого отряда.
    attach_activity(s, a, &mut result);
    Some(result)
}

pub(super) fn attach_timing(view: &mut Value, s: &State, n: u64) {
    if let Some(value) = timing(s, n) {
        view["timing"] = value;
    }
}

pub(in crate::session) fn view(
    s: &State,
    prefix: &str,
    key: &str,
    slots: [String; 5],
) -> Result<Value, String> {
    use crate::session::{atlas, orders};
    let cmd = atlas::depart(s, prefix, key, Some(slots))?;
    let (offer, f) = orders::options(s, prefix, &cmd)?;
    let scenario = crate::company::comparison::manual_scenario(offer.select(key).ok_or(STALE)?)?;
    let wanted = current(s, scenario.clone(), &f)?;
    let rows = &s.trails.company.samples;
    let Some(selected) = rows
        .values()
        .rev()
        .find(|a| a.key == wanted && a.ticks > 0 && a.elapsed > 0)
    else {
        return Ok(
            json!({"matched":false,"groups":[],"reason":"Для этого строя и снаряжения нет полных циклов."}),
        );
    };
    let mut groups = vec![group(s, selected)?];
    for a in rows.values() {
        if a.window != selected.window
            || a.elapsed != selected.elapsed
            || a.key == wanted
            || a.ticks == 0
        {
            continue;
        }
        let slots = a.slots.map(HeroId::new);
        if let Ok((other, _)) = s.locks()?.prepare(&s.roster()?, &s.inventory, slots)
            && current(s, scenario.clone(), &other).ok() == Some(a.key)
        {
            groups.push(group(s, a)?);
        }
    }
    Ok(json!({"matched":true,"groups":groups,"reason":""}))
}
