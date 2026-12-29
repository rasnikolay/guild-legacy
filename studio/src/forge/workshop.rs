//! Для одной записи профиля. Вызывающий сохраняет черновик вместе со сплавом,
//! повышает ревизию и отбрасывает оба значения при отказе хранилища.
use super::{Amount, Item, ItemId, Location, PRICES, Treasury};
use crate::campaign::State;
use crate::ids::HeroId;
use crate::loadouts::{Preset, references};
use crate::roster::MAX_MEMBERS;
use std::num::NonZeroU128;

#[derive(Clone, Copy, Default, Debug, Eq, PartialEq)]
pub struct Workshop {
    pub alloy: u64,
    pub plan_escort: bool,
    pub plan_mining: bool,
}
impl Workshop {
    /// Число ещё не оплаченных заказов включает предлагаемую отправку.
    pub fn check_capacity(self, pending: u64) -> Result<(), &'static str> {
        self.alloy
            .checked_add(pending)
            .map(|_| ())
            .ok_or("Нет места для сплава.")
    }

    pub fn unlocked(self) -> bool {
        self.plan_escort && self.plan_mining
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Alloy,
    Reforge,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Review {
    campaign: NonZeroU128,
    revision: u64,
    action: Action,
    location: Location,
    links: [Option<(HeroId, Preset)>; MAX_MEMBERS * 2],
    workshop: Workshop,
    treasury: Treasury,
    before: Item,
    after: Item,
    cost: Amount,
    alloy: u64,
}

const CHANGED: &str = "Условия кузницы изменились. Сравните ещё раз.";
impl Review {
    pub fn new(
        s: &State,
        workshop: Workshop,
        id: ItemId,
        action: Action,
    ) -> Result<Self, &'static str> {
        let before = *s.inventory.item(id).ok_or(CHANGED)?;
        let location = s.inventory.location(id).ok_or(CHANGED)?;
        let owner = match location {
            Location::Storage => None,
            Location::Equipped(hero, _) => Some(hero),
        };
        s.locks()?.guard(&s.inventory, owner, &[id])?;
        if !s.treasury.progress().forge_unlocked() {
            return Err("Кузница откроется после первой победы.");
        }
        let (after, cost, alloy) = match action {
            Action::Alloy => {
                let after = before
                    .sharpened()
                    .map_err(|_| "Дальнейшая заточка недоступна.")?;
                let mut cost = PRICES[usize::from(before.level())];
                cost.metal = cost.metal.checked_sub(1).ok_or("Сплав не требуется.")?;
                (after, cost, 1)
            }
            Action::Reforge => {
                let after = before
                    .switched()
                    .map_err(|_| "Нужен синий клинок со свойством.")?;
                if !workshop.unlocked() {
                    return Err("Нужны оба чертежа мастерской.");
                }
                (after, Amount::default(), 3)
            }
        };
        // Сверяем адреса наборов, даже если число ссылок не изменилось.
        let mut linked = references(&s.loadouts, id).map(|(hero, preset, _)| (hero, preset));
        let links = std::array::from_fn(|_| linked.next());
        if linked.next().is_some() {
            return Err(CHANGED);
        }
        Ok(Self {
            links,
            campaign: s.campaign,
            revision: s.revision,
            action,
            location,
            workshop,
            treasury: s.treasury,
            before,
            after,
            cost,
            alloy,
        })
    }
    pub fn before(&self) -> Item {
        self.before
    }
    pub fn after(&self) -> Item {
        self.after
    }
    pub fn cost(&self) -> Amount {
        self.cost
    }
    pub fn alloy_cost(&self) -> u64 {
        self.alloy
    }
    pub fn payment(&self) -> Result<(Treasury, Workshop), &'static str> {
        let alloy = self
            .workshop
            .alloy
            .checked_sub(self.alloy)
            .ok_or("Не хватает сплава.")?;
        let treasury = self
            .treasury
            .pay(self.cost)
            .map_err(|_| "Не хватает золота или металла.")?;
        Ok((
            treasury,
            Workshop {
                alloy,
                ..self.workshop
            },
        ))
    }
    pub fn confirm(&self, s: &mut State, workshop: &mut Workshop) -> Result<(), &'static str> {
        let id = self.before.id();
        if Self::new(s, *workshop, id, self.action)? != *self {
            return Err(CHANGED);
        }
        let (treasury, next) = self.payment()?;
        match self.action {
            Action::Alloy => s.inventory.sharpen(id),
            Action::Reforge => s.inventory.reforge(id),
        }
        .map_err(|_| CHANGED)?;
        s.treasury = treasury;
        *workshop = next;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::FOUNDER,
        inventory::{ItemDef, ItemSpec, Property, Quality, Slot},
        loadouts::{Context, Loadout, Preset},
        sorting::{Decision, History, Keep, Rule, Rules, automatic},
        stats::stats,
    };

    fn fixture() -> (State, Workshop, ItemId) {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Blade,
                quality: Quality::Blue,
                base: 8,
                property: Some(Property::Group(3)),
            })
            .unwrap()
            .id;
        (
            s,
            Workshop {
                alloy: 7,
                plan_escort: true,
                plan_mining: true,
            },
            id,
        )
    }

    #[test]
    fn смена_должна_сохранить_выдачу_и_обновить_оба_набора() {
        let (mut s, mut w, id) = fixture();
        s.inventory.equip(FOUNDER, id).unwrap();
        s.inventory.set_pinned(id, true).unwrap();
        s.inventory.sharpen(id).unwrap();
        let original = *s.inventory.item(id).unwrap();
        for p in [Preset::First, Preset::Second] {
            let set = Loadout::capture(
                s.loadouts[0].get(p).name.clone(),
                s.inventory.equipped(FOUNDER).unwrap(),
            );
            s.loadouts[0].save(p, set, &s.inventory).unwrap();
        }
        let damage = |s: &State| {
            let st = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
            (st.basic(2, false), st.basic(1, true))
        };
        assert_eq!(damage(&s), (12, 9));
        let r = Review::new(&s, w, id, Action::Reforge).unwrap();
        r.confirm(&mut s, &mut w).unwrap();
        assert_eq!(damage(&s), (9, 13));
        assert_eq!(w.alloy, 4);
        assert_eq!(
            s.inventory.item(id),
            Some(&Item::restore_with_reforge(original.issued(), 1, true, true).unwrap())
        );
        for p in [Preset::First, Preset::Second] {
            let preview = s.loadouts[0]
                .preview(
                    p,
                    &s.inventory,
                    Context {
                        hero: FOUNDER,
                        generation: 1,
                        revision: s.revision,
                        busy_heroes: &[],
                        busy_items: &[],
                    },
                )
                .unwrap();
            assert_eq!(
                preview.slot(Slot::Blade).after.unwrap().property,
                Some(Property::Shield(4))
            );
        }
        Review::new(&s, w, id, Action::Reforge)
            .unwrap()
            .confirm(&mut s, &mut w)
            .unwrap();
        assert_eq!(s.inventory.item(id), Some(&original));
    }

    #[test]
    fn сплав_должен_заменять_один_металл_без_сброса_свойства() {
        let (mut s, mut w, id) = fixture();
        Review::new(&s, w, id, Action::Reforge)
            .unwrap()
            .confirm(&mut s, &mut w)
            .unwrap();
        let r = Review::new(&s, w, id, Action::Alloy).unwrap();
        r.confirm(&mut s, &mut w).unwrap();
        assert_eq!(w.alloy, 3);
        assert_eq!(s.treasury.balance(), Amount::default());
        let item = s.inventory.item(id).unwrap();
        assert_eq!(
            (item.level(), item.effective_property()),
            (1, Some(Property::Shield(4)))
        );
    }

    #[test]
    fn повторное_подтверждение_не_должно_списывать_сплав() {
        let (mut s, mut w, id) = fixture();
        let r = Review::new(&s, w, id, Action::Reforge).unwrap();
        r.confirm(&mut s, &mut w).unwrap();
        let saved = (s.clone(), w);
        assert!(r.confirm(&mut s, &mut w).is_err());
        assert_eq!((s, w), saved);
    }

    #[test]
    fn смена_владельца_должна_отменить_просмотр() {
        let (mut s, mut w, id) = fixture();
        let r = Review::new(&s, w, id, Action::Reforge).unwrap();
        s.inventory.equip(FOUNDER, id).unwrap();
        let saved = (s.clone(), w);
        assert!(r.confirm(&mut s, &mut w).is_err());
        assert_eq!((s, w), saved);
    }

    #[test]
    fn нехватка_не_должна_менять_вещь_и_казну() {
        let (mut s, mut w, id) = fixture();
        w.alloy = 2;
        let saved = (s.clone(), w);
        let r = Review::new(&s, w, id, Action::Reforge).unwrap();
        assert!(r.confirm(&mut s, &mut w).is_err());
        assert_eq!((s, w), saved);
    }

    #[test]
    fn один_чертёж_не_должен_открывать_мастерскую() {
        let (s, mut w, id) = fixture();
        w.plan_mining = false;
        assert!(Review::new(&s, w, id, Action::Reforge).is_err());
    }

    #[test]
    fn перенос_не_должен_добавлять_свойство_начальному_клинку() {
        let (s, _, _) = fixture();
        let original = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap();
        assert!(Item::restore_with_reforge(original.issued(), 0, false, true).is_err());
    }

    #[test]
    fn изменение_должно_отменять_ручную_партию_и_исключать_авторазбор() {
        let (mut s, mut w, id) = fixture();
        let review = crate::salvage::Review::new(&s, &[id]).unwrap();
        Review::new(&s, w, id, Action::Reforge)
            .unwrap()
            .confirm(&mut s, &mut w)
            .unwrap();
        let saved = s.clone();
        assert_eq!(
            review.apply(&mut s),
            Err(crate::forge::ForgeError::StalePreview)
        );
        assert_eq!(s, saved);
        let mut history = History::new(s.latest_attempt());
        let report = automatic::arrivals(
            &mut s,
            &mut history,
            Rules {
                automatic: true,
                blue: Rule::Salvage,
                ..Rules::default()
            },
            ItemId::new(1).unwrap(),
            |_| {
                Some(automatic::Evidence {
                    part: crate::sorting::Part::Ordinary,
                    target: false,
                    excluded: false,
                    busy: false,
                    unique: false,
                    returning: false,
                })
            },
        )
        .unwrap();
        assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Excluded));
        assert!(s.inventory.item(id).is_some());
    }
}
