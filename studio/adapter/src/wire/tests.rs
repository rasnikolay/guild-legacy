use super::*;
use guild_core::{
    Campaign, CampaignCommand,
    battle::BattleOutcome::{self, Defeat, Victory},
    expedition::{ENCOUNTERS, Expedition},
    progression::{Founder, WeaponId},
};
use guild_systems::{drops, inventory::Slot};
use std::num::{NonZeroU32, NonZeroU64};

fn roundtrip(state: &State) -> State {
    let bytes = encode(state).unwrap();
    let restored = decode(&bytes).unwrap();
    assert!(&restored == state, "Состояние изменилось после чтения");
    restored
}

// Снимки первых двух версий создаём в памяти в исходном порядке полей.
// Через Snapshot::decode проходят и эти примеры, и результат штатной записи v3.
fn legacy(version: u32, body: &str) -> Snapshot {
    let checksum = format!("{:x}", Sha256::digest(body.as_bytes()));
    let json = format!(
        r#"{{"kind":"guild-legacy","format":{version},"body":{body},"checksum":"{checksum}"}}"#
    );
    Snapshot::decode(json.as_bytes()).unwrap()
}

fn v1() -> Snapshot {
    legacy(
        1,
        r#"{"campaign_id":"0000000000000000000000000000002a","story":"test","guild":"Тест","revision":2}"#,
    )
}

fn v2() -> Snapshot {
    legacy(
        2,
        concat!(
            r#"{"identity":{"campaign_id":"ffffffffffffffffffffffffffffffff","story":"test","guild":"Тест","revision":18446744073709551615},"#,
            r#""equipped":{"id":18446744073709551615,"damage":4294967295},"storage":[{"id":7,"damage":3},{"id":1,"damage":4}],"experience":400}"#
        ),
    )
}

fn finish(campaign: &mut Campaign, outcome: BattleOutcome) {
    let point = campaign.expedition().active().unwrap();
    campaign
        .apply(CampaignCommand::FinishEncounter {
            point,
            outcome,
            steps: 120,
        })
        .unwrap();
}

fn won() -> Campaign {
    let initial = Campaign::new(NonZeroU128::MAX, "test", "Тест").unwrap();
    let mut campaign = Campaign::restore(
        initial.id(),
        initial.story(),
        initial.guild_name(),
        "Имя",
        initial.founder().clone(),
        Expedition::default(),
    )
    .unwrap();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    for _ in 0..ENCOUNTERS {
        finish(&mut campaign, Victory);
    }
    campaign
}

fn v3(campaign: Campaign) -> State {
    let bytes = Snapshot::first(campaign).encode();
    let snapshot = Snapshot::decode(&bytes).unwrap();
    let state = migrate(&snapshot).unwrap();
    assert_eq!(snapshot.encode(), bytes);
    state
}

#[test]
fn перенос_v1_должен_сохранить_идентичность_и_начальные_значения() {
    let state = roundtrip(&migrate(&v1()).unwrap());
    assert_eq!(state.campaign.get(), 42);
    assert_eq!(state.revision, 2);
    assert_eq!(state.founder, "Рен");
    assert_eq!(state.progress, PersonalProgress::default());
    assert_eq!(state.treasury, Treasury::default());
    assert_eq!(
        state.inventory,
        Inventory::migrate(FOUNDER, (1, 3), []).unwrap()
    );
    assert!(state.active.is_none() && state.last.is_none());
}

#[test]
fn перенос_v2_должен_сохранить_порядок_и_полную_разрядность() {
    let state = roundtrip(&migrate(&v2()).unwrap());
    assert_eq!(state.campaign, NonZeroU128::MAX);
    assert_eq!(state.revision, u64::MAX);
    assert_eq!(state.progress, PersonalProgress::from_legacy(400));
    assert_eq!(
        state.inventory,
        Inventory::migrate(FOUNDER, (u64::MAX, u32::MAX), [(7, 3), (1, 4)]).unwrap()
    );
}

#[test]
fn перенос_v3_должен_сохранить_точку_и_прежнюю_выдачу_после_обмена() {
    let mut campaign = won();
    let id = campaign
        .expedition()
        .last()
        .unwrap()
        .reward
        .unwrap()
        .weapon
        .id;
    campaign.apply(CampaignCommand::EquipWeapon(id)).unwrap();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    finish(&mut campaign, Victory);
    let state = roundtrip(&v3(campaign));
    assert_eq!(state.founder, "Имя");
    assert_eq!(
        state.active,
        Some(Checkpoint {
            attempt: 2,
            encounter: 2,
            completed_steps: 120
        })
    );
    let equipped = state
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Blade)
        .unwrap();
    assert_eq!(equipped.id().get(), u128::from(id.0.get()));
    assert_eq!(equipped.issued().source, Source::Route);
    assert_eq!(state.last.unwrap().reward, Some(equipped.issued()));
    assert_eq!(state.progress.total_experience(), 25);
    assert_eq!(state.treasury.balance(), Amount { gold: 5, metal: 2 });
}

#[test]
fn перенос_v3_должен_зачесть_победу_после_поражения_без_новой_выдачи() {
    let mut campaign = won();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    finish(&mut campaign, Defeat);
    let state = roundtrip(&v3(campaign));
    assert_eq!(state.treasury.wins(), 1);
    assert_eq!(state.treasury.balance(), Amount { gold: 5, metal: 2 });
    assert!(state.last.unwrap().reward.is_none());
    assert_eq!(state.inventory.storage()[0].issued().source, Source::Legacy);
}

#[test]
fn формат_должен_сохранить_изменения_отдельно_от_выдачи() {
    let mut state = v3(won());
    let reward = state.last.unwrap().reward.unwrap();
    state.inventory.sharpen(reward.id).unwrap();
    state.inventory.set_pinned(reward.id, true).unwrap();
    state.treasury = state.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
    state.progress = PersonalProgress::restore(400, Some(PersonalChoice::Health)).unwrap();
    roundtrip(&state);
}

#[test]
fn формат_должен_сохранить_счётчик_и_итог_после_разбора() {
    let mut state = v3(won());
    let last = state.last.as_mut().unwrap();
    state
        .inventory
        .remove_from_storage(last.reward.unwrap().id)
        .unwrap();
    state.treasury = state.treasury.after_salvage(1).unwrap();
    last.salvaged = true;
    roundtrip(&state);
}

#[test]
fn формат_должен_сохранить_новый_номер_за_границей_u64() {
    let mut state = migrate(&v2()).unwrap();
    let reward = state
        .inventory
        .issue(drops::for_win(NonZeroU64::MIN))
        .unwrap();
    state.treasury = state.treasury.after_victory(5).unwrap();
    state.progress.gain_experience(25).unwrap();
    state.last = Some(Outcome {
        attempt: 1,
        encounter: ENCOUNTERS,
        steps: 3,
        reward: Some(reward),
        salvaged: false,
    });
    state.trails.history = state.legacy_history().unwrap();
    state.sort_history = guild_systems::sorting::History::new(1);
    let restored = roundtrip(&state);
    assert_eq!(
        restored.inventory.last_item_id().get(),
        u128::from(u64::MAX) + 1
    );
}

#[test]
fn перенос_v3_должен_вместить_склад_на_границе_одного_мибибайта() {
    let weapon = |id| Weapon {
        id: WeaponId(NonZeroU64::new(id).unwrap()),
        damage: NonZeroU32::MIN,
    };
    let storage = (2..=105_300)
        .map(weapon)
        .chain([weapon(u64::MAX)])
        .collect();
    let founder = Founder::restore(weapon(1), storage, 0).unwrap();
    let sample = |guild: &str, name: &str| {
        let campaign = Campaign::restore(
            NonZeroU128::MAX,
            "test",
            guild,
            name,
            founder.clone(),
            Expedition::default(),
        )
        .unwrap();
        Snapshot::first(campaign).encode()
    };
    // Доводим до лимита именно каноническое тело, без пробелов после JSON.
    let budget = MAX_BYTES - sample("a", "b").len() + 2;
    let bytes = sample(&"a".repeat(budget / 2), &"b".repeat(budget - budget / 2));
    assert_eq!(bytes.len(), MAX_BYTES);
    let state = migrate(&Snapshot::decode(&bytes).unwrap()).unwrap();
    // Все прежние клинки наносят 1 урон. За ними идёт один стартовый запасной.
    let (spare, old) = state.inventory.storage().split_last().unwrap();
    assert_eq!(old.len(), 105_300);
    assert_eq!(
        spare.issued().source,
        guild_systems::inventory::Source::Starter
    );
    assert_eq!(spare.id().get(), u128::from(u64::MAX) + 1);
    assert_eq!(spare.value(), 3);
    let restored = roundtrip(&state);
    assert!(
        restored
            .inventory
            .storage()
            .iter()
            .zip(founder.storage())
            .all(
                |(item, original)| item.id().get() == u128::from(original.id.0.get())
                    && item.value() == original.damage.get()
            )
    );
}

#[test]
fn формат_не_должен_принимать_снимок_другого_пакета() {
    let snapshot = v1();
    assert!(decode(&snapshot.encode()).is_err());
    assert!(Snapshot::decode(&encode(&migrate(&snapshot).unwrap()).unwrap()).is_err());
}

#[test]
fn чтение_должно_отказать_до_разбора_слишком_большого_снимка() {
    assert_eq!(decode(&vec![0; MAX_BYTES + 1]).unwrap_err(), TOO_LARGE);
}

#[test]
fn кодировщик_не_должен_обрезать_слишком_большой_склад() {
    let mut state = migrate(&v1()).unwrap();
    // В компактной последовательности каждой паре нужны 32 байта даже без
    // учёта заголовка. Гарантируем превышение, не зависящее от размера полей.
    let storage = (0..(MAX_BYTES / 32 + 1) as u64).map(|i| (u64::MAX - i, u32::MAX));
    state.inventory = Inventory::migrate(FOUNDER, (1, 3), storage).unwrap();
    assert!(matches!(encode(&state), Err(error) if error == TOO_LARGE));
}

fn envelope() -> Envelope {
    serde_json::from_slice(&encode(&v3(won())).unwrap()).unwrap()
}

#[test]
fn прежняя_запись_должна_различать_уровень_и_закрепление_без_пересчёта() {
    let inv = Inventory::new(FOUNDER);
    let issued = inv.items().next().unwrap().issued();
    assert_eq!(issued.spec.quality, Quality::Gray);
    for code in 0..=7 {
        let saved = SavedItem::Ranked(issued.into(), code);
        let bytes = serde_json::to_vec(&saved).unwrap();
        let item = serde_json::from_slice::<SavedItem>(&bytes)
            .unwrap()
            .restore()
            .unwrap();
        assert_eq!((item.level(), item.pinned()), (code % 4, code >= 4));
        assert_eq!(serde_json::to_vec(&SavedItem::from(&item)).unwrap(), bytes);
        if item.level() < 3 {
            let next = item.sharpened().unwrap();
            assert_eq!(next.level(), item.level() + 1);
            assert_eq!(next.pinned(), item.pinned());
        }
    }
}

#[test]
fn кодировщик_не_должен_увеличивать_запись_при_снятии_закрепления() {
    let mut s = v3(won());
    let id = s.last.unwrap().reward.unwrap().id;
    s.inventory.set_pinned(id, true).unwrap();
    let pinned = encode(&s).unwrap();
    s.inventory.set_pinned(id, false).unwrap();
    assert!(encode(&s).unwrap().len() <= pinned.len());
    assert!(
        decode(&pinned)
            .unwrap()
            .inventory
            .item(id)
            .unwrap()
            .pinned()
    );
}

#[test]
fn чтение_должно_поддерживать_прежнюю_подробную_форму() {
    let result = modified(|body| {
        for item in &mut body.storage {
            if let SavedItem::Ranked(_, _) = item {
                let SavedItem::Ranked(issue, code) = std::mem::replace(item, SavedItem::Pair(1, 1))
                else {
                    unreachable!()
                };
                *item = SavedItem::Full(issue, code % 4, code >= 4);
            }
        }
    })
    .unwrap();
    assert_eq!(result, v3(won()));
}

#[test]
fn чтение_не_должно_пропускать_последнее_число_неполной_пары() {
    assert!(modified(|body| body.storage.push(SavedItem::Series(vec![4, 5, 6, 7, 8]))).is_err());
}

#[test]
fn чтение_не_должно_допускать_переполнение_урона_в_серии() {
    assert!(
        modified(|body| body
            .storage
            .push(SavedItem::Series(vec![4, 5, 6, u64::MAX])))
        .is_err()
    );
}

#[test]
fn чтение_не_должно_нормализовать_неизвестную_ступень() {
    assert!(
        modified(|body| {
            let SavedItem::Ranked(_, code) = &mut body.storage[0] else {
                panic!("Ожидается выданная вещь")
            };
            *code = 8;
        })
        .is_err()
    );
}

fn modified(change: impl FnOnce(&mut Body)) -> Result<State, String> {
    let mut data = envelope();
    change(&mut data.body);
    data.checksum = data.body.checksum().unwrap();
    decode(&serde_json::to_vec(&data).unwrap())
}

#[test]
fn чтение_не_должно_принимать_изменение_без_пересчёта_суммы() {
    let mut data = envelope();
    data.body.revision += 1;
    assert!(decode(&serde_json::to_vec(&data).unwrap()).is_err());
}

#[test]
fn чтение_не_должно_принимать_чужую_сигнатуру() {
    let mut data = envelope();
    data.kind = "guild-legacy".into();
    assert!(decode(&serde_json::to_vec(&data).unwrap()).is_err());
}

#[test]
fn чтение_не_должно_принимать_неизвестную_версию() {
    let mut data = envelope();
    data.format += 1;
    assert!(decode(&serde_json::to_vec(&data).unwrap()).is_err());
}

#[test]
fn чтение_не_должно_пропускать_неизвестные_поля() {
    let mut data = serde_json::to_value(envelope()).unwrap();
    data["body"]["unknown"] = true.into();
    assert!(decode(&serde_json::to_vec(&data).unwrap()).is_err());
}

#[test]
fn чтение_не_должно_дублировать_надетый_id_на_складе() {
    assert!(modified(|body| body.storage.push(SavedItem::Pair(1, 3))).is_err());
}

#[test]
fn чтение_не_должно_принимать_нулевую_базу() {
    assert!(modified(|body| body.gear[0] = SavedItem::Pair(1, 0)).is_err());
}

#[test]
fn чтение_не_должно_принимать_неоднозначный_номер() {
    assert!(modified(|body| body.counter = "02".into()).is_err());
}

#[test]
fn чтение_не_должно_принимать_переполнение_u128() {
    assert!(modified(|body| body.counter = format!("{}0", u128::MAX)).is_err());
}

#[test]
fn чтение_не_должно_принимать_номер_выше_счётчика() {
    assert!(modified(|body| body.counter = "1".into()).is_err());
}

#[test]
fn чтение_не_должно_принимать_преждевременный_выбор() {
    assert!(modified(|body| body.growth.1 = Some(Choice(PersonalChoice::Attack))).is_err());
}

#[test]
fn чтение_не_должно_терять_связь_с_последней_выдачей() {
    assert!(modified(|body| body.storage.clear()).is_err());
}

#[test]
fn чтение_не_должно_принимать_побед_больше_закрытых_попыток() {
    assert!(modified(|body| body.funds.2 = 2).is_err());
}

#[test]
fn запись_не_должна_принимать_нулевую_ревизию() {
    let mut state = v3(won());
    state.revision = 0;
    assert!(encode(&state).is_err());
}

#[test]
fn разбор_партии_должен_сохраниться_одной_ревизией_без_повторной_выдачи() {
    use guild_systems::{campaign::Command, salvage::Review};
    let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    state.inventory = Inventory::migrate(FOUNDER, (1, 10), [(2, 9), (3, 10)]).unwrap();
    state = state
        .apply(state.revision, Command::Begin)
        .unwrap()
        .unwrap();
    for _ in 0..3 {
        let finish = Command::Finish {
            point: state.active.unwrap(),
            won: true,
            steps: 20,
        };
        state = state.apply(state.revision, finish).unwrap().unwrap();
    }
    let reward = state.last.unwrap().reward.unwrap().id;
    let review = Review::new(&state, &[ItemId::new(2).unwrap(), reward]).unwrap();
    let metal = state.treasury.balance().metal + review.metal();
    let command = Command::Salvage(Box::new(review));
    let saved = roundtrip(
        &state
            .apply(state.revision, command.clone())
            .unwrap()
            .unwrap(),
    );
    assert_eq!(saved.revision, state.revision + 1);
    assert_eq!(saved.treasury.balance().metal, metal);
    assert!(saved.last.unwrap().salvaged);
    assert!(saved.apply(saved.revision, command).is_err());
}

#[test]
fn перенесённый_итог_должен_сохранить_номер_встречи_без_выдуманных_подробностей() {
    let mut lost = won();
    lost.apply(CampaignCommand::BeginExpedition).unwrap();
    finish(&mut lost, Victory);
    finish(&mut lost, Defeat);
    for campaign in [won(), lost] {
        let state = v3(campaign);
        let last = state.last.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", &state).unwrap();
        library.select("next-1").unwrap();
        let mut game = crate::session::Session::open(dir.path()).unwrap();
        let report =
            game.request(serde_json::json!({"op":"report","run_id":last.attempt.to_string()}));
        assert_eq!(report["page"], "receipt");
        assert_eq!(report["view"]["room"], last.encounter);
        assert!(report["view"]["battle"].is_null());
        assert_eq!(report["view"]["won"], last.reward.is_some());
    }
}
