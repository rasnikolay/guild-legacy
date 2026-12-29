use super::*;
use crate::inventory::{ItemDef, ItemSpec, Quality};

const VERSION: Version = Version {
    generation: 7,
    revision: 41,
};
const FREE: Busy<'static> = Busy {
    heroes: &[],
    items: &[],
};

fn a() -> HeroId {
    HeroId::new(17).unwrap()
}

fn b() -> HeroId {
    HeroId::new(24).unwrap()
}

fn founder() -> Hero {
    Hero {
        id: a(),
        name: "А".into(),
        progress: PersonalProgress::restore(525, Some(PersonalChoice::Health)).unwrap(),
    }
}

fn fact() -> JoinFact {
    JoinFact::Confirmed {
        id: b(),
        name: "Б".into(),
    }
}

fn pair() -> (Roster, Inventory) {
    let mut inventory = Inventory::migrate(a(), (1, 9), [(u64::MAX, 7)]).unwrap();
    let (mut roster, _) = Roster::migrate(founder(), &inventory).unwrap();
    roster.join(&mut inventory, fact()).unwrap();
    (roster, inventory)
}

fn blade(inventory: &Inventory, hero: HeroId) -> ItemId {
    inventory
        .equipped(hero)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
        .id()
}

fn boots(inventory: &mut Inventory) -> ItemId {
    inventory
        .issue(ItemSpec {
            def: ItemDef::Boots,
            base: 4,
            quality: Quality::Gray,
            property: None,
        })
        .unwrap()
        .id
}

fn party(roster: &Roster, inventory: &Inventory, slots: formation::Slots) -> Formation {
    Formation::restore(
        slots,
        formation::Roster {
            available: &roster.available(inventory, FREE).unwrap(),
            limit: PARTY_LIMIT,
        },
    )
    .unwrap()
}

#[test]
fn перенос_должен_сохранить_единственного_героя_с_прежним_имуществом_и_выбором() {
    let mut inventory = Inventory::migrate(a(), (1, 9), [(9, 6), (7, 3)]).unwrap();
    let id = blade(&inventory, a());
    inventory.set_pinned(id, true).unwrap();
    inventory.sharpen(id).unwrap();
    let before = inventory.clone();
    let (roster, formation) = Roster::migrate(founder(), &inventory).unwrap();
    assert_eq!(roster.founder(), a());
    assert_eq!(roster.heroes(), &[founder()]);
    assert_eq!(formation.slots(), [Some(a()), None, None, None, None]);
    assert_eq!(inventory, before);
}

#[test]
fn перенос_не_должен_принимать_чужого_владельца() {
    let inventory = Inventory::new(b());
    assert_eq!(
        Roster::migrate(founder(), &inventory),
        Err(Error::OwnerMismatch)
    );
}

#[test]
fn восстановление_не_должно_подменять_героя_дубликатом() {
    let (_, inventory) = pair();
    assert_eq!(
        Roster::restore(a(), vec![founder(), founder()], &inventory),
        Err(Error::DuplicateHero(a()))
    );
}

#[test]
fn неподтверждённое_присоединение_не_должно_давать_героя_или_вещи() {
    let mut inventory = Inventory::new(a());
    let (mut roster, _) = Roster::migrate(founder(), &inventory).unwrap();
    let before = (roster.clone(), inventory.clone());
    assert_eq!(
        roster.join(&mut inventory, JoinFact::Unconfirmed),
        Err(Error::Unconfirmed)
    );
    assert_eq!((roster, inventory), before);
}

#[test]
fn присоединение_должно_дать_личное_оружие_без_изменения_строя() {
    let mut inventory = Inventory::new(a());
    let (mut roster, formation) = Roster::migrate(founder(), &inventory).unwrap();
    let issued = roster.join(&mut inventory, fact()).unwrap();
    assert_eq!(blade(&inventory, b()), issued.id);
    assert_ne!(blade(&inventory, a()), issued.id);
    assert_eq!(
        roster.hero(b()).unwrap().progress,
        PersonalProgress::default()
    );
    assert_eq!(formation.slots(), [Some(a()), None, None, None, None]);
}

#[test]
fn повтор_факта_после_загрузки_не_должен_повторить_выдачу() {
    let (roster, mut inventory) = pair();
    let mut restored = Roster::restore(a(), roster.heroes().to_vec(), &inventory).unwrap();
    let before = inventory.clone();
    assert_eq!(
        restored.join(&mut inventory, fact()),
        Err(Error::DuplicateHero(b()))
    );
    assert_eq!(restored, roster);
    assert_eq!(inventory, before);
}

#[test]
fn сбой_выдачи_не_должен_добавить_героя_без_оружия() {
    let gear = Inventory::new(a()).equipped(a()).unwrap().clone();
    let mut inventory =
        Inventory::restore(ItemId::new(u128::MAX).unwrap(), [(a(), gear)], vec![]).unwrap();
    let (mut roster, _) = Roster::migrate(founder(), &inventory).unwrap();
    let before = (roster.clone(), inventory.clone());
    assert_eq!(
        roster.join(&mut inventory, fact()),
        Err(Error::Inventory(InventoryError::IdExhausted))
    );
    assert_eq!((roster, inventory), before);
}

#[test]
fn одиночный_поход_должен_изменить_только_развитие_участника() {
    let (mut roster, inventory) = pair();
    let solo = party(&roster, &inventory, [None, None, None, None, Some(b())]);
    roster.gain_experience(&solo, 400).unwrap();
    assert_eq!(
        roster.choose(b(), FREE, ChoiceContext::Home, PersonalChoice::Attack),
        Ok(ChoiceChange::Changed)
    );
    assert_eq!(
        roster.hero(b()).unwrap().progress,
        PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap()
    );
    assert_eq!(roster.hero(a()).unwrap(), &founder());
}

#[test]
fn переполнение_у_второго_участника_не_должно_дать_частичный_опыт() {
    let (mut roster, inventory) = pair();
    let both = party(
        &roster,
        &inventory,
        [Some(b()), Some(a()), None, None, None],
    );
    let before = roster.clone();
    assert_eq!(
        roster.gain_experience(&both, u64::MAX),
        Err(Error::Growth(GrowthError::ExperienceOverflow))
    );
    assert_eq!(roster, before);
}

#[test]
fn общий_поход_должен_дать_обоим_полную_порцию_опыта() {
    let (mut roster, inventory) = pair();
    let both = party(
        &roster,
        &inventory,
        [None, Some(b()), None, Some(a()), None],
    );
    roster.gain_experience(&both, 25).unwrap();
    assert_eq!(roster.hero(a()).unwrap().progress.total_experience(), 550);
    assert_eq!(roster.hero(b()).unwrap().progress.total_experience(), 25);
}

#[test]
fn список_для_строя_не_должен_предлагать_занятого_героя() {
    let (roster, inventory) = pair();
    let busy = Busy {
        heroes: &[a()],
        ..FREE
    };
    assert_eq!(roster.available(&inventory, busy).unwrap(), [b()]);
}

#[test]
fn список_для_строя_не_должен_предлагать_героя_с_занятой_вещью() {
    let (roster, inventory) = pair();
    let busy = Busy {
        items: &[blade(&inventory, b())],
        ..FREE
    };
    assert_eq!(roster.available(&inventory, busy).unwrap(), [a()]);
}

#[test]
fn занятый_герой_не_должен_сменить_личный_выбор() {
    let (mut roster, _) = pair();
    let busy = Busy {
        heroes: &[a()],
        ..FREE
    };
    assert_eq!(
        roster.choose(a(), busy, ChoiceContext::Home, PersonalChoice::Attack),
        Err(Error::HeroBusy(a()))
    );
    assert_eq!(roster.hero(a()).unwrap(), &founder());
}

fn preview(roster: &Roster, inventory: &Inventory) -> Preview {
    roster
        .preview(inventory, VERSION, FREE, b(), blade(inventory, a()))
        .unwrap()
}

#[test]
fn просмотр_должен_показать_обе_стороны_без_записи() {
    let (roster, inventory) = pair();
    let before = inventory.clone();
    let plan = preview(&roster, &inventory);
    assert_eq!(plan.previous_owner(), Some((a(), "А")));
    assert_eq!(plan.recipient(), (b(), "Б"));
    assert_eq!(plan.incoming().id(), blade(&inventory, a()));
    assert_eq!(plan.replaced().unwrap().id(), blade(&inventory, b()));
    drop(plan);
    assert_eq!(inventory, before);
}

#[test]
fn обмен_должен_оставить_оружие_у_обоих_и_сохранить_полные_номера() {
    let (roster, mut inventory) = pair();
    let first = blade(&inventory, a());
    let second = blade(&inventory, b());
    assert!(second.get() > u128::from(u64::MAX));
    let plan = preview(&roster, &inventory);
    roster.confirm(&mut inventory, VERSION, FREE, plan).unwrap();
    assert_eq!(blade(&inventory, a()), second);
    assert_eq!(blade(&inventory, b()), first);
    assert_eq!(inventory.items().count(), 3);
}

#[test]
fn перенос_в_пустое_место_должен_сохранить_заточку_и_закрепление() {
    let (roster, mut inventory) = pair();
    let id = boots(&mut inventory);
    inventory.equip(a(), id).unwrap();
    inventory.sharpen(id).unwrap();
    inventory.set_pinned(id, true).unwrap();
    let original = *inventory.item(id).unwrap();
    let plan = roster.preview(&inventory, VERSION, FREE, b(), id).unwrap();
    assert_eq!(plan.replaced(), None);
    roster.confirm(&mut inventory, VERSION, FREE, plan).unwrap();
    assert_eq!(inventory.equipped(a()).unwrap().get(Slot::Boots), None);
    assert_eq!(
        inventory.equipped(b()).unwrap().get(Slot::Boots),
        Some(&original)
    );
    assert_eq!(inventory.items().filter(|item| item.id() == id).count(), 1);
}

#[test]
fn замена_со_склада_должна_вернуть_прежнюю_вещь_в_ту_же_строку() {
    let (roster, mut inventory) = pair();
    let old = blade(&inventory, a());
    let id = inventory.storage()[0].id();
    let plan = roster.preview(&inventory, VERSION, FREE, a(), id).unwrap();
    assert_eq!(plan.previous_owner(), None);
    roster.confirm(&mut inventory, VERSION, FREE, plan).unwrap();
    assert_eq!(blade(&inventory, a()), id);
    assert_eq!(inventory.storage()[0].id(), old);
}

fn rejected(
    roster: &Roster,
    inventory: &mut Inventory,
    plan: Preview,
    version: Version,
    busy: Busy<'_>,
    error: Error,
) {
    let before = inventory.clone();
    assert_eq!(roster.confirm(inventory, version, busy, plan), Err(error));
    assert_eq!(*inventory, before);
}

#[test]
fn подтверждение_не_должно_пройти_на_новой_ревизии() {
    let (roster, mut inventory) = pair();
    let plan = preview(&roster, &inventory);
    rejected(
        &roster,
        &mut inventory,
        plan,
        Version {
            revision: 42,
            ..VERSION
        },
        FREE,
        Error::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_пройти_после_смены_сеанса() {
    let (roster, mut inventory) = pair();
    let plan = preview(&roster, &inventory);
    rejected(
        &roster,
        &mut inventory,
        plan,
        Version {
            generation: 8,
            ..VERSION
        },
        FREE,
        Error::StalePreview,
    );
}

#[test]
fn второй_просмотр_не_должен_повторить_уже_проведённый_обмен() {
    let (roster, mut inventory) = pair();
    let first = preview(&roster, &inventory);
    let second = preview(&roster, &inventory);
    roster
        .confirm(&mut inventory, VERSION, FREE, first)
        .unwrap();
    rejected(
        &roster,
        &mut inventory,
        second,
        VERSION,
        FREE,
        Error::Inventory(InventoryError::SameHero),
    );
}

#[test]
fn подтверждение_не_должно_снять_другую_вещь_у_получателя() {
    let (roster, mut inventory) = pair();
    let plan = preview(&roster, &inventory);
    inventory.equip(b(), inventory.storage()[0].id()).unwrap();
    rejected(
        &roster,
        &mut inventory,
        plan,
        VERSION,
        FREE,
        Error::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_заменить_обмен_выдачей_со_склада() {
    let (roster, mut inventory) = pair();
    let plan = preview(&roster, &inventory);
    inventory.equip(a(), inventory.storage()[0].id()).unwrap();
    rejected(
        &roster,
        &mut inventory,
        plan,
        VERSION,
        FREE,
        Error::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_изменить_вещи_занятого_героя_с_любой_стороны() {
    let (roster, mut inventory) = pair();
    for hero in [a(), b()] {
        let plan = preview(&roster, &inventory);
        rejected(
            &roster,
            &mut inventory,
            plan,
            VERSION,
            Busy {
                heroes: &[hero],
                ..FREE
            },
            Error::HeroBusy(hero),
        );
    }
}

#[test]
fn подтверждение_не_должно_переместить_вещь_занятую_после_просмотра() {
    let (roster, mut inventory) = pair();
    for id in [blade(&inventory, a()), blade(&inventory, b())] {
        let plan = preview(&roster, &inventory);
        rejected(
            &roster,
            &mut inventory,
            plan,
            VERSION,
            Busy {
                items: &[id],
                ..FREE
            },
            Error::ItemBusy(id),
        );
    }
}
