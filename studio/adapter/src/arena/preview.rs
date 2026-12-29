//! Действующее свойство уже входит в Stats. Не читаем исходное описание
//! выдачи, оно может отличаться от свойства после работы в кузнице.
mod clip;
use super::*;
use guild_systems::ids::HeroId;

/// После усиления первого занятого места. Встречный удар уже готов,
/// incoming показывает силу до защиты, а не потерю здоровья.
#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct FirstExchange {
    #[serde(serialize_with = "hero_string")]
    pub hero_id: HeroId,
    pub tick: u64,
    pub remaining: [Remaining; 2],
    pub incoming: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reply: Option<OpeningReply>,
}

/// Замах, объявленный между первым и вторым усилениями. contact_tick
/// остаётся плановым даже при срыве. Отсутствие срыва не предсказывает урон.
#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct OpeningReply {
    pub actor_id: u32,
    pub start_tick: u64,
    pub contact_tick: u64,
    pub threat: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub stop_tick: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<&'static str>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct StrikePreview {
    pub group: u32,
    pub shielded: u32,
}

pub fn strike_preview(stats: &Stats, build: Build) -> StrikePreview {
    StrikePreview {
        group: build.damage(stats, 2, false),
        shielded: build.damage(stats, 1, true),
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct ComparisonPreview {
    pub opening: Opening,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub secondary_excluded: Option<&'static str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reserve_excluded: Option<&'static str>,
    pub max_hp: u32,
    pub group: u32,
    pub shielded: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub early_win: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub exchange: Option<Exchange>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sweep: Option<SweepPreview>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct SweepPreview {
    #[serde(serialize_with = "hero_string")]
    pub hero_id: HeroId,
    pub tick: u64,
    pub hits: [SweepHit; 2],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct SweepHit {
    pub victim_id: u32,
    pub damage: u32,
    pub hp: u32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct Exchange {
    pub hp_after_volley: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub second_hp_after_volley: Option<u32>,
    pub attack: Secondary,
    pub damage: [u32; 2],
    pub hp_after_pair: u32,
    pub blocked: u32,
}

impl ComparisonPreview {
    /// Для выбранной попытки. Сравниваем только прогноз по тем же двум
    /// целям без щита. Более поздний Размах не заменяет первый.
    pub fn matches_sweep(&self, pair: &SweepPair) -> Option<bool> {
        let expected = self.sweep?;
        let [a, b] = pair.hits;
        if pair.room != self.opening.room
            || pair.hero_id != expected.hero_id
            || a.action_id != b.action_id
            || a.actor_id != b.actor_id
            || pair.hits.map(|h| h.victim_id) != expected.hits.map(|h| h.victim_id)
            || pair
                .hits
                .iter()
                .any(|h| h.tick != expected.tick || h.shield_loss != 0 || h.shield != 0)
        {
            return None;
        }
        Some(pair.hits.map(|h| (h.damage, h.hp)) == expected.hits.map(|h| (h.damage, h.hp)))
    }
}

impl Plan {
    /// Сравниваются два готовых плана с одинаковым залом. Заказ с отдельной
    /// встречей не подменяем обычным третьим залом.
    pub fn comparison(&self, id: HeroId) -> Result<ComparisonPreview, String> {
        let data = self
            .scenario
            .as_ref()
            .ok_or("Для сравнения нужен сценарий.")?;
        let team = self
            .build
            .into_iter()
            .map(|b| (self.stats.clone(), b))
            .chain(self.allies.iter().map(|a| (a.stats.clone(), a.build)))
            .collect::<Vec<_>>();
        let (stats, build) = team
            .iter()
            .find(|(_, b)| b.hero_id == id)
            .ok_or("Герой вне строя.")?;
        let slots = self
            .first_slot
            .into_iter()
            .chain(self.allies.iter().map(|a| a.slot))
            .collect::<Vec<_>>();
        let opening = data
            .opening_at(&team, &slots)?
            .into_iter()
            .find(|r| r.room == self.room)
            .ok_or("Нет прогноза для этой встречи.")?;
        let (setup, _) = self.setup()?;
        let hero = Member::new(
            HERO,
            self.first_slot.unwrap_or(0),
            stats,
            Some(*build),
            setup.hero_hp,
        )?;
        let base = strike_preview(stats, *build);
        // Оба частных прогноза предполагают усиление каждого участника в начале.
        let volley = team
            .iter()
            .all(|(_, b)| b.opens_with_power(setup.enemies.len() > 1));
        let practice =
            volley && data.battle_id == 6 && data.key().difficulty == 0 && self.room == 1;
        let pair = volley
            && self.tactical()
            && (self.route, data.battle_id, data.key().difficulty, self.room) == (1, 1, 0, 1);
        Ok(ComparisonPreview {
            opening,
            secondary_excluded: build.secondary.and_then(|skill| opening.exclusion(skill)),
            reserve_excluded: self
                .reserve_for(id)
                .and_then(|skill| opening.exclusion(skill)),
            max_hp: hero.hero_max,
            group: base.group,
            shielded: base.shielded,
            early_win: (practice || pair).then_some(opening.targets == 0),
            sweep: if pair && self.build == Some(*build) {
                first_sweep(&hero, stats, *build, &setup, &opening)
            } else {
                None
            },
            exchange: if practice && team.len() == 1 {
                exchange(hero, stats, *build, &setup, opening)
            } else {
                None
            },
        })
    }
}

// Оба прогноза требуют двух живых целей и определённого второго приёма.
// На черновике участника применяем тот же откат и порядок мест, что в бою.
fn pair_after_power(hero: &Member, setup: &Setup, expected: Secondary) -> Option<[Foe; 2]> {
    let [first, second] = setup.enemies.as_slice() else {
        return None;
    };
    let targets = [*first, *second].map(|base| Foe {
        health: Target {
            hp: base.hp,
            shield: 0,
        },
        base,
        max_shield: 0,
    });
    let mut draft = hero.clone();
    if draft.prepare(&targets, 0).0 != Move::Power
        || draft.next_active(&targets, WINDUP_TICKS + RECOVERY_TICKS, false)
            != Some(skills::Active::Skill(expected))
    {
        return None;
    }
    Some(targets)
}

// Только эта пара. Первый герой переживает исходные замахи даже без блока.
// Следующий тяжёлый замах возможен у первой цели, уже выбранной обоими
// рядами. Союзники бьют повторно позже, поэтому остатки залпа ещё актуальны.
fn first_sweep(
    hero: &Member,
    stats: &Stats,
    build: Build,
    setup: &Setup,
    opening: &Opening,
) -> Option<SweepPreview> {
    if build.secondary != Some(Secondary::Sweep) || opening.targets != 2 || opening.shield != 0 {
        return None;
    }
    let mut targets = pair_after_power(hero, setup, Secondary::Sweep)?;
    let incoming: u32 = targets.iter().map(|f| f.intent(false).damage).sum();
    for (foe, row) in targets.iter_mut().zip(opening.remaining) {
        foe.health.hp = row?.hp;
    }
    if hero.hero_max <= incoming || hero.priority(&targets)? != targets[0].base.id {
        return None;
    }
    let primary = build.damage(stats, 2, false);
    let strike = |i: usize, damage| {
        let row = opening.remaining[i]?;
        let hit = Target {
            hp: row.hp,
            shield: row.shield,
        }
        .hit(damage);
        Some(SweepHit {
            victim_id: row.id,
            damage: hit.hp_loss,
            hp: hit.remaining.hp,
        })
    };
    Some(SweepPreview {
        hero_id: build.hero_id,
        tick: WINDUP_TICKS * 2 + RECOVERY_TICKS,
        hits: [
            strike(0, primary)?,
            strike(1, skills::sweep_damage(primary, Some(build)))?,
        ],
    })
}

// На 70-м шаге выбор угрозы уже зависит от оставшихся HP. Ниже порога
// меняются и момент контакта, и возможность перехвата. Не экстраполируем.
fn exchange(
    mut hero: Member,
    stats: &Stats,
    build: Build,
    setup: &Setup,
    opening: Opening,
) -> Option<Exchange> {
    let attack = build.secondary?;
    pair_after_power(&hero, setup, attack)?;
    let hp = opening.remaining[0]?.hp;
    let second = opening.remaining[1]?.hp;
    if hp <= setup.enemies[0].hp / 2 || second <= setup.enemies[1].hp / 2 {
        return None;
    }
    let primary = build.damage(stats, 2, false);
    let secondary = match attack {
        Secondary::Sweep => skills::sweep_damage(primary, Some(build)),
        Secondary::BraceHit => {
            hero.brace
                .start(1, build.branch == Some(Branch::Defense), true);
            0
        }
        _ => return None,
    };
    let damage = [primary.min(hp), secondary.min(second)];
    let simultaneous = damage[0] < hp && damage[1] < second;
    let mut automatic = simultaneous;
    for ((enemy, loss), before) in setup.enemies.iter().zip(damage).zip([hp, second]) {
        if loss < before {
            hero.receive(
                enemy.damage,
                &mut automatic,
                simultaneous,
                false,
                None,
                &mut Value::Null,
            );
        }
    }
    Some(Exchange {
        hp_after_volley: hp,
        second_hp_after_volley: (second != hp).then_some(second),
        attack,
        damage,
        hp_after_pair: hero.hero.hp,
        blocked: hero.blocked,
    })
}
