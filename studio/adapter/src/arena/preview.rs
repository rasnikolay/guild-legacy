//! Действующее свойство уже входит в Stats. Не читаем исходное описание
//! выдачи, оно может отличаться от свойства после работы в кузнице.
use super::*;
use guild_systems::ids::HeroId;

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
    pub max_hp: u32,
    pub group: u32,
    pub shielded: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub early_win: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub exchange: Option<Exchange>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct Exchange {
    pub hp_after_volley: u32,
    pub attack: Secondary,
    pub damage: [u32; 2],
    pub hp_after_pair: u32,
    pub blocked: u32,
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
        let opening = data
            .opening(&team)?
            .into_iter()
            .find(|r| r.room == self.room)
            .ok_or("Нет прогноза для этой встречи.")?;
        let (setup, _) = self.setup()?;
        let hero = Member::new(HERO, 0, stats, Some(*build), setup.hero_hp)?;
        let base = strike_preview(stats, *build);
        let practice = data.battle_id == 6 && data.key().difficulty == 0 && self.room == 1;
        Ok(ComparisonPreview {
            opening,
            max_hp: hero.hero_max,
            group: base.group,
            shielded: base.shielded,
            early_win: practice.then_some(opening.targets == 0),
            exchange: if practice && team.len() == 1 {
                exchange(hero, stats, *build, &setup)
            } else {
                None
            },
        })
    }
}

// На 70-м шаге выбор угрозы уже зависит от оставшихся HP. Ниже порога
// меняются и момент контакта, и возможность перехвата. Не экстраполируем.
fn exchange(mut hero: Member, stats: &Stats, build: Build, setup: &Setup) -> Option<Exchange> {
    let attack = build.secondary?;
    let hp = setup.enemies[0]
        .hp
        .saturating_sub(scenarios::power_damage(stats));
    if hp <= setup.enemies[0].hp / 2 {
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
    let damage = [primary.min(hp), secondary.min(hp)];
    let simultaneous = damage.iter().all(|d| *d < hp);
    let mut automatic = simultaneous;
    for (enemy, loss) in setup.enemies.iter().zip(damage) {
        if loss < hp {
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
        attack,
        damage,
        hp_after_pair: hero.hero.hp,
        blocked: hero.blocked,
    })
}
