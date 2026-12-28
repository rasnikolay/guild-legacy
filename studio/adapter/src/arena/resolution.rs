//! Фиксируем уже готовые действия до нанесения урона. Внутри шага порядок
//! расстановки определяет, кому засчитывается фактически снятое здоровье.
use super::*;
use guild_systems::stats::Contact;

fn hit_event(hit: Contact, mut event: Value, events: &mut Vec<Value>) {
    event["damage"] = hit.hp_loss.into();
    event["hp"] = hit.remaining.hp.into();
    event["shield_loss"] = hit.shield_loss.into();
    event["shield"] = hit.remaining.shield.into();
    events.push(event);
}

impl Snapshot {
    pub(super) fn alive(&self) -> impl Iterator<Item = &Foe> {
        self.targets.iter().filter(|e| e.health.hp > 0)
    }

    pub(super) fn hero_index(&self, actor: u32) -> Option<usize> {
        self.heroes.iter().position(|h| h.actor == actor)
    }

    fn standing(&self, actor: u32) -> bool {
        if let Some(index) = self.hero_index(actor) {
            self.heroes[index].hero.hp > 0
        } else {
            self.alive().any(|e| e.base.id == actor)
        }
    }

    fn front(&self) -> Option<u32> {
        self.heroes.iter().find(|h| h.hero.hp > 0).map(|h| h.actor)
    }
}

impl Combat {
    fn begin(&mut self, tick: u64, events: &mut Option<Vec<Value>>) {
        // Противники объявляют угрозы до выбора ответа героев.
        for i in 0..self.clocks.len() {
            let clock = &self.clocks[i];
            if !clock.ready(tick) || !self.state.standing(clock.actor) {
                continue;
            }
            let mut mark = options::Mark::default();
            let mut intent = None;
            let (skill, victims) = if let Some(index) = self.state.hero_index(clock.actor) {
                if let Some(mend) = self.state.prepare_mend(index, tick) {
                    mend
                } else {
                    let hero = &mut self.state.heroes[index];
                    if self.tactical
                        && let Some(target) = tactics::intercept(&self.clocks, tick)
                        && hero.selected != target
                    {
                        hero.selected = target;
                        if let Some(out) = events {
                            out.push(
                                json!({"kind":"selected","target_id":target,"actor_id":hero.actor}),
                            );
                        }
                    }
                    hero.choose(&self.state.targets, tick, &mut mark)
                }
            } else if self.tactical {
                let foe = self
                    .state
                    .alive()
                    .find(|f| f.base.id == clock.actor)
                    .unwrap();
                let decision = self.clocks[i].decide(foe, self.state.targets.len() == 1);
                intent = Some(decision);
                (Move::Counter, vec![decision.victim(&self.state.heroes)])
            } else {
                (
                    Move::Counter,
                    vec![self.state.front().expect("встреча продолжается")],
                )
            };
            let action = self.clocks[i].start(tick, self.next_id, skill, victims, intent);
            action.mark = mark;
            if let Some(out) = events {
                out.push(action.windup("started"));
            }
            self.next_id += 1;
        }
    }

    fn resolve(&mut self, due: &[Action], events: &mut Option<Vec<Value>>) {
        let live: Vec<_> = self.state.alive().map(|e| e.base.id).collect();
        let mut guards = [false; 3];
        for (index, h) in self.state.heroes.iter().enumerate() {
            guards[index] = due
                .iter()
                .filter(|a| a.skill == Move::Counter && a.victims[0] == h.actor)
                .count()
                > 1;
        }
        let simultaneous = guards;
        for action in due {
            if action.skill == Move::Mend {
                continue;
            }
            if action.skill == Move::Counter {
                let victim = action.victims[0];
                let index = self.state.hero_index(victim).expect("зафиксированная цель");
                let damage = action
                    .intent
                    .map(|intent| intent.damage)
                    .unwrap_or_else(|| {
                        self.state
                            .targets
                            .iter()
                            .find(|f| f.base.id == action.actor)
                            .unwrap()
                            .base
                            .damage
                    });
                let flank = action.intent.is_some_and(|i| i.threat == Threat::Flank);
                let (hero, ally) = self.state.defenders(index, flank);
                let prior_blocked = hero.blocked;
                let mut heavy_guard = true;
                let guard = if action.intent.is_some_and(|i| i.threat == Threat::Heavy) {
                    &mut heavy_guard
                } else {
                    &mut guards[index]
                };
                if self.tactical && hero.hero.hp == 0 {
                    *guard = false;
                }
                let mut event = events
                    .as_ref()
                    .map(|_| action.event("contact", victim))
                    .unwrap_or_default();
                let last = hero.cover.last_charge();
                let (hit, source) =
                    hero.receive(damage, guard, simultaneous[index], flank, ally, &mut event);
                let blocked = hero.blocked - prior_blocked;
                if let Some(intent) = action.intent {
                    if simultaneous[index] {
                        hero.facts.simultaneous_loss += hit.hp_loss;
                    }
                    if intent.threat == Threat::Flank && hero.slot >= 2 {
                        hero.facts.rear_loss += hit.hp_loss;
                        hero.confirm_reply(action, hit.hp_loss, false);
                    }
                    hero.evidence.contact(action, intent, &hit, blocked);
                }
                if let Some(owner) = last
                    && hero.cover.last_charge().is_none()
                {
                    self.state.rally(owner, index, action.contact, &mut event);
                }
                moment::record(&mut self.state.moment, action, victim, hit, blocked);
                if let Some(out) = events {
                    hit_event(hit, event, out);
                }
                if let Some(cover) = source.credit() {
                    self.state.credit_cover(cover);
                }
                source.record(&mut self.state, index, action, blocked, hit.hp_loss);
                continue;
            }
            let index = self
                .state
                .hero_index(action.actor)
                .expect("участник замаха");
            let hero = &mut self.state.heroes[index];
            let stats = &self.stats[index];
            let primary = self
                .state
                .targets
                .iter()
                .find(|e| e.base.id == action.victims[0])
                .expect("цель замаха");
            let shielded = primary.health.shield > 0;
            let ordinary = match hero.build {
                Some(build) => build.damage(stats, live.len(), shielded),
                None => stats.basic(live.len(), shielded),
            };
            let mut useful = false;
            let mut shattered = false;
            // Первый контакт живёт только до конца этого действия.
            let mut first_sweep = None;
            for (position, &victim) in action.victims.iter().enumerate() {
                if !live.contains(&victim) {
                    continue;
                }
                let foe = self
                    .state
                    .targets
                    .iter_mut()
                    .find(|f| f.base.id == victim)
                    .unwrap();
                let damage = match action.skill {
                    Move::Power => scenarios::power_damage(stats),
                    Move::Sweep if position != 0 => skills::sweep_damage(ordinary, hero.build),
                    _ => ordinary,
                };
                let before = foe.health;
                let finish = action.skill == Move::Sunder
                    && live.len() == 1
                    && hero.effects.choice == Some(Specialization::Finish);
                let extra = if finish && before.shield == 0 {
                    before.hp.saturating_sub(damage).min(2)
                } else {
                    0
                };
                let relay = if action.skill == Move::Basic {
                    hero.effects
                        .basic_bonus(before.hp.saturating_add(before.shield), damage)
                } else {
                    None
                };
                let damage = damage
                    .saturating_add(extra)
                    .saturating_add(relay.map_or(0, |(_, d)| d));
                let (hit, bonus) =
                    schools::strike(&mut foe.health, damage, action.skill, hero.build, finish);
                self.state.volley.record(action, victim, hit);
                moment::record(&mut self.state.moment, action, victim, hit, 0);
                hero.shield_bonus += bonus;
                if self.tactical {
                    hero.facts.hp_dealt += hit.hp_loss;
                    hero.note_reply(&self.clocks, action, victim, hit);
                    hero.facts.shield_removed += hit.shield_loss;
                    if hit.shield_loss > 0 {
                        *hero.facts.shield_contacts.get_or_insert(0) += 1;
                        if hit.remaining.shield == 0 {
                            // Порядок контактов шага уже задан расчётом, в том числе в фоне.
                            self.state.last_break = Some((
                                action.actor,
                                ShieldBreak {
                                    tick: action.contact,
                                    action_id: action.id,
                                    victim_id: victim,
                                    hp: hit.remaining.hp,
                                },
                            ));
                        }
                    }
                    if action.skill != Move::Power
                        && live.len() == 1
                        && hit.shield_loss > 0
                        && hit.remaining.shield > 0
                    {
                        hero.facts.shielded_followups += 1;
                    }
                }
                shattered |=
                    action.skill == Move::Sunder && before.shield > 0 && hit.remaining.shield == 0;
                let changed = useful_change(before, hit.remaining);
                useful |= changed;
                if changed && action.skill == Move::Sweep && hero.sweep.is_none() {
                    let row = VolleyHit::contact(action, victim, hit);
                    if position == 0 {
                        first_sweep = Some(row);
                    } else if let Some(first) = first_sweep
                        && first.victim_id != victim
                    {
                        hero.sweep = Some([first, row].into());
                    }
                }
                if let Some(out) = events {
                    let mut event = action.event("contact", victim);
                    if extra > 0 {
                        event["finish_damage"] = extra.into();
                    }
                    if let Some((id, d)) = relay {
                        event["relay_damage"] = d.into();
                        event["relay_action_id"] = id.into();
                    }
                    if action.skill == Move::Sunder {
                        event["shield_bonus"] = bonus.into();
                    }
                    hit_event(hit, event, out);
                }
            }
            hero.credit(action, useful);
            if shattered {
                self.state.relay(
                    index,
                    action.id,
                    events.as_mut().and_then(|out| out.last_mut()),
                );
            }
            if action.skill == Move::Cover && live.contains(&action.victims[0]) {
                let contact = events.as_mut().and_then(|out| out.last_mut());
                self.state.apply_cover(index, action, useful, contact);
            }
        }
    }

    fn cancel(
        &mut self,
        tick: u64,
        due: &[Action],
        finished: bool,
        events: &mut Option<Vec<Value>>,
    ) {
        for clock in &mut self.clocks {
            let Some(pending) = clock.pending() else {
                continue;
            };
            let interrupter = due.iter().find_map(|action| {
                if action.skill == Move::Mend {
                    return None;
                }
                let index = self.state.hero_index(action.actor)?;
                let h = &self.state.heroes[index];
                (action.victims.contains(&clock.actor)
                    && (action.skill == Move::Power
                        || h.hero.hp <= h.hero_max / 2
                        || pending.intent.is_some_and(|i| i.threat == Threat::Heavy)))
                .then_some((index, action))
            });
            let mut pair_ticks = 0;
            let reason = if !self.state.standing(clock.actor) {
                if pending.intent.is_some_and(|i| i.threat == Threat::Flank)
                    && let Some(index) = self.state.hero_index(pending.victims[0])
                {
                    self.state.heroes[index].confirm_reply(pending, 0, true);
                }
                "death"
            } else if finished {
                "finished"
            } else if !pending.victims.iter().any(|id| self.state.standing(*id)) {
                "target_unavailable"
            } else if let Some((index, source)) = interrupter {
                self.state.heroes[index].interrupted += 1;
                if let Some(intent) = pending.intent {
                    let victim = self
                        .state
                        .hero_index(pending.victims[0])
                        .expect("цель замаха");
                    if intent.threat == Threat::Heavy {
                        let victim_id = Some(Recipient(self.state.heroes[victim].id()));
                        self.state.heroes[index]
                            .facts
                            .heavy_stagger
                            .get_or_insert(HeavyStagger {
                                victim_id,
                                tick,
                                contact_tick: pending.contact,
                                action_id: pending.id,
                                by_action_id: source.id,
                                by_attack: source.skill,
                            });
                    }
                    if intent.threat == Threat::Heavy
                        && !self
                            .state
                            .heroes
                            .iter()
                            .any(|h| h.evidence.heavy_interrupted())
                    {
                        pair_ticks = self.state.heroes[index].accelerate(tick);
                    }
                    self.state.heroes[victim].evidence.interrupted(intent);
                }
                "stagger"
            } else {
                continue;
            };
            if let Some(action) = clock.interrupt(tick)
                && let Some(out) = events
            {
                let mut event = action.windup("interrupted");
                event["reason"] = reason.into();
                if self.tactical
                    && reason == "stagger"
                    && let Some((_, source)) = interrupter
                {
                    if pair_ticks > 0 {
                        event["pair_ticks"] = pair_ticks.into();
                    }
                    event["by_actor_id"] = source.actor.into();
                    event["by_action_id"] = source.id.into();
                }
                out.push(event);
            }
        }
    }

    pub(super) fn advance(&mut self, step: &mut Step<'_>, emit: bool) -> Option<Vec<Value>> {
        let tick = step.tick.0;
        let mut events = emit.then(Vec::new);
        let due: Vec<_> = self
            .clocks
            .iter_mut()
            .filter_map(|c| {
                let action = c.take_due(tick)?;
                if self.varied && action.skill == Move::Counter {
                    c.delay_recovery(u64::from(step.draw() % 5));
                }
                Some(action)
            })
            .collect();
        if !due.is_empty() {
            self.resolve(&due, &mut events);
            let standing = self.state.front().is_some();
            let finished = !standing || self.state.alive().next().is_none();
            self.cancel(tick, &due, finished, &mut events);
            // Часы героев идут в порядке мест. Все уже готовые атаки прошли.
            for action in due.iter().filter(|a| a.skill == Move::Mend) {
                self.state.mend(action, finished, &mut events);
            }
            self.state.finish_contacts(&mut events);
            self.state
                .volley
                .finish_step(tick, &self.clocks, &self.state.targets);
            if finished {
                self.state.result = Some((standing, tick + 1));
                if let Some(out) = events.as_mut() {
                    out.push(json!({"kind":"finished","outcome":if standing {"victory"} else {"defeat"}}));
                }
                return Some(events.unwrap_or_default());
            }
            for hero in &mut self.state.heroes {
                if hero.hero.hp == 0 {
                    continue;
                }
                let id = hero
                    .priority(&self.state.targets)
                    .expect("встреча продолжается");
                if hero.selected != id {
                    hero.selected = id;
                    let Some(out) = events.as_mut() else { continue };
                    let mut event = json!({"kind":"selected","target_id":id});
                    if self.party {
                        event["actor_id"] = hero.actor.into();
                    }
                    out.push(event);
                }
            }
        }
        let before = self.next_id;
        self.begin(tick, &mut events);
        // Фоновый шаг обновляет снимок при тех же изменениях, без сборки JSON.
        (!due.is_empty() || self.next_id != before).then(|| events.unwrap_or_default())
    }
}
