//! Снимок для одного героя хранит экипировку со всеми источниками прибавок.
//! Цена — копия Equipment при старте и прогнозе. Склад не нужен ни при ударе,
//! ни при сравнении по ссылке. Подтверждение замены остаётся у владельца вещей.
//! Item уже проверяет базу и заточку. Все слагаемые неотрицательны, поэтому
//! насыщение на каждом сложении даёт тот же результат, что ограничение итога.
//! После замены пересчитываем сумму с нуля, чтобы не вычитать из насыщенной атаки.

use crate::circle::Bonuses;
use crate::collections::Summary;
use crate::growth::{PersonalBonuses, PersonalProgress};
use crate::ids::{HeroId, ItemId};
use crate::inventory::{Equipment, Inventory, InventoryError, Item, Property, Slot};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Stats {
    equipment: Equipment,
    personal: PersonalBonuses,
    chapter: PersonalBonuses,
    guild: Bonuses,
    collection: Summary,
    attack: u32,
    health_bonus: u32,
}

/// Базовые характеристики из экипировки и личного выбора. Кампания добавляет круг через with_guild.
pub fn stats(equipped: &Equipment, personal: &PersonalProgress) -> Stats {
    Stats::calculate(
        equipped.clone(),
        personal.bonuses(),
        PersonalBonuses::default(),
        Bonuses::default(),
    )
}

impl Stats {
    fn calculate(
        equipment: Equipment,
        personal: PersonalBonuses,
        chapter: PersonalBonuses,
        guild: Bonuses,
    ) -> Self {
        let collection = Summary::equipped(&equipment);
        let mut attack = personal.attack.saturating_add(chapter.attack);
        let mut health_bonus = personal
            .health
            .saturating_add(chapter.health)
            .saturating_add(collection.bonus.health);
        for item in equipment.items() {
            if item.slot().is_attack() {
                attack = attack.saturating_add(item.value());
            } else {
                health_bonus = health_bonus.saturating_add(item.value());
            }
        }
        Self {
            equipment,
            personal,
            chapter,
            guild,
            collection,
            attack,
            health_bonus,
        }
    }

    /// При замене круга используем исходные числа, даже если итог достиг предела.
    pub fn with_guild(mut self, bonuses: Bonuses) -> Self {
        self.guild = bonuses;
        self
    }

    pub fn guild_timing(&self) -> Option<(u8, bool)> {
        let b = self.guild;
        (b.pace != 0 || b.echo).then_some((b.pace.min(25), b.echo))
    }

    /// Прибавки действуют лишь на экземпляр для боя в главе.
    pub fn for_chapter(self, level: u64, lessons: [u8; 2], guard: bool) -> Self {
        let rank = (level.saturating_sub(1) / 3).min(10) as u32;
        let chapter = PersonalBonuses {
            attack: rank + u32::from(lessons[0]) + u32::from(!guard),
            health: 2 * rank + 6 * u32::from(lessons[1]) + 10 * u32::from(guard),
        };
        Self::calculate(self.equipment, self.personal, chapter, self.guild)
    }

    pub fn collection(&self) -> Summary {
        self.collection
    }

    pub fn attack(&self) -> u32 {
        self.attack.saturating_add(self.guild.attack)
    }

    pub fn health_bonus(&self) -> u32 {
        self.health_bonus.saturating_add(self.guild.health)
    }

    pub fn start_hp(&self, base_hp: u32) -> u32 {
        base_hp.saturating_add(self.health_bonus())
    }

    pub fn personal(&self) -> PersonalBonuses {
        self.personal
    }

    /// Через Item доступны ID, происхождение, качество, ступень и фактический вклад.
    pub fn equipment(&self) -> &Equipment {
        &self.equipment
    }

    pub fn properties(&self) -> impl Iterator<Item = (ItemId, Property)> + '_ {
        self.equipment.items().filter_map(|item| {
            item.effective_property()
                .map(|property| (item.id(), property))
        })
    }

    /// Урон до поглощения щитом и ограничения остатком HP. Живых считаем вместе
    /// с выбранной целью в момент контакта.
    pub fn basic(&self, alive: usize, shielded: bool) -> u32 {
        let collection = self.collection.bonus;
        let bonus = match alive {
            0 => 0,
            1 => collection.single.saturating_add(self.guild.single),
            _ => collection.group.saturating_add(self.guild.group),
        };
        let damage = self
            .attack()
            .saturating_add(bonus)
            .saturating_add(if shielded { self.guild.shield } else { 0 });
        self.properties()
            .fold(damage, |damage, (_, property)| match property {
                Property::Group(value) if alive >= 2 => damage.saturating_add(value),
                Property::Shield(value) if shielded => damage.saturating_add(value),
                _ => damage,
            })
    }

    pub fn basic_contact(&self, alive: usize, target: &mut Target) -> Contact {
        target.hit(self.basic(alive, target.shield > 0))
    }

    fn with_item(&self, item: &Item, slot: Slot) -> Result<Self, InventoryError> {
        let others = self
            .equipment
            .items()
            .filter(|worn| worn.slot() != slot && worn.id() != item.id())
            .map(|worn| (worn.slot(), *worn));
        let equipped = Equipment::restore(others.chain([(slot, *item)]))?;
        Ok(Self::calculate(
            equipped,
            self.personal,
            self.chapter,
            self.guild,
        ))
    }

    /// Для прохода по inventory.storage() передавайте каждую строку по ссылке.
    pub fn compare_item(&self, item: &Item) -> Result<Comparison, InventoryError> {
        self.compare_item_at(item, item.slot())
    }

    pub fn compare_item_at(&self, item: &Item, slot: Slot) -> Result<Comparison, InventoryError> {
        Ok(Comparison {
            before: self.clone(),
            after: self.with_item(item, slot)?,
        })
    }

    /// Для вещи со склада сравниваем две ступени при условии, что её наденут.
    /// Доступ, цена и оплата проверяются в кузнице.
    pub fn preview_sharpen(&self, item: &Item) -> Result<Comparison, InventoryError> {
        self.preview_sharpen_at(item, item.slot())
    }

    pub fn preview_sharpen_at(
        &self,
        item: &Item,
        slot: Slot,
    ) -> Result<Comparison, InventoryError> {
        let next = item.sharpened()?;
        Ok(Comparison {
            before: self.with_item(item, slot)?,
            after: self.with_item(&next, slot)?,
        })
    }
}

/// Подробный прогноз для выбранного ID. Один поиск предмета в текущем имуществе.
pub fn compare(
    inventory: &Inventory,
    hero: HeroId,
    personal: &PersonalProgress,
    id: ItemId,
) -> Result<Comparison, InventoryError> {
    let equipped = inventory
        .equipped(hero)
        .ok_or(InventoryError::UnknownHero)?;
    let item = inventory.item(id).ok_or(InventoryError::UnknownItem)?;
    stats(equipped, personal).compare_item(item)
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Comparison {
    pub before: Stats,
    pub after: Stats,
}

impl Comparison {
    pub fn attack(&self) -> Change {
        Change::new(self.before.attack(), self.after.attack())
    }

    pub fn health_bonus(&self) -> Change {
        Change::new(self.before.health_bonus(), self.after.health_bonus())
    }

    pub fn start_hp(&self, base_hp: u32) -> Change {
        Change::new(self.before.start_hp(base_hp), self.after.start_hp(base_hp))
    }

    pub fn basic(&self, alive: usize, shielded: bool) -> Change {
        Change::new(
            self.before.basic(alive, shielded),
            self.after.basic(alive, shielded),
        )
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Change {
    pub before: u32,
    pub after: u32,
    pub delta: i64,
}

impl Change {
    fn new(before: u32, after: u32) -> Self {
        Self {
            before,
            after,
            delta: i64::from(after) - i64::from(before),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Target {
    pub shield: u32,
    pub hp: u32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Contact {
    pub shield_loss: u32,
    pub hp_loss: u32,
    pub remaining: Target,
}

impl Target {
    /// Принимает итоговый урон, в том числе после усиления удара в бою.
    pub fn hit(&mut self, damage: u32) -> Contact {
        let shield_loss = self.shield.min(damage);
        let hp_loss = self.hp.min(damage - shield_loss);
        self.shield -= shield_loss;
        self.hp -= hp_loss;
        Contact {
            shield_loss,
            hp_loss,
            remaining: *self,
        }
    }
}

#[cfg(test)]
#[path = "stats/tests.rs"]
mod tests;
