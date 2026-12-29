//! Только вымышленная кампания в отдельном временном каталоге. Без движка.
//! Фильтр и страницы принадлежат клиенту. На границе Session проверяем
//! передаваемые номера, отмену, устаревший просмотр и подтверждённую запись.
use guild_studio::{session::Session, store::Store};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, State},
    ids::ItemId,
    inventory::{Inventory, Slot},
    loadouts::{Loadout, Preset},
};
use serde_json::{Value, json};
use std::{collections::BTreeSet, num::NonZeroU128};

fn id(n: u128) -> ItemId {
    ItemId::new(n).unwrap()
}

// Встречи не запускаются. Подтверждённые результаты проводим по одной ревизии.
fn award(store: &Store) -> State {
    let mut state = store.read().unwrap().unwrap();
    for room in 0..=ENCOUNTERS {
        let command = if room == 0 {
            Command::Begin
        } else {
            Command::Finish {
                point: state.active.unwrap(),
                won: true,
                steps: 97,
            }
        };
        let next = state.apply(state.revision, command).unwrap().unwrap();
        store.commit(&state, &next).unwrap();
        state = next;
    }
    state
}

fn bag(session: &mut Session, request: Value) -> Value {
    let reply = session.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], "bag");
    reply["view"].clone()
}

fn available(view: &Value) -> Vec<String> {
    view["rows"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|row| row["can_salvage"] == true)
        .map(|row| row["id"].as_str().unwrap().to_owned())
        .collect()
}

fn preview(session: &mut Session, ids: &[String]) -> Value {
    let v = bag(session, json!({"op":"salvage_preview","ids":ids}));
    assert_eq!(v["code"], "preview");
    let offer = &v["offer"];
    assert_eq!(offer["count"], ids.len());
    assert_eq!(offer["metal"], ids.len());
    let actual: BTreeSet<String> = serde_json::from_value(offer["ids"].clone()).unwrap();
    assert_eq!(actual, ids.iter().cloned().collect());
    json!({"op":"confirm","key":offer["key"].as_str().unwrap()})
}

#[test]
fn ручная_партия_после_отмены_и_новой_выдачи_должна_дать_десять_металла_один_раз() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s.inventory = Inventory::migrate(FOUNDER, (1, 10), (2..=14).map(|n| (n, 9))).unwrap();
    s.inventory.set_pinned(id(2), true).unwrap();
    let mut spare = Loadout::empty("Запас");
    spare.slots[Slot::Blade as usize] = Some(id(3));
    s.loadouts[0]
        .save(Preset::Second, spare, &s.inventory)
        .unwrap();
    store.initialize(&s).unwrap();
    let initial = award(&store);
    let mut session = Session::open(dir.path()).unwrap();
    let first = bag(&mut session, json!({"op":"bag"}));
    let all = available(&first);
    assert_eq!(all, (4..=15).map(|n| n.to_string()).collect::<Vec<_>>());

    // Две страницы по 8 строк. Снимаем по одной отметке на каждой.
    let mut chosen = BTreeSet::new();
    for page in all.chunks(8) {
        chosen.extend(page.iter().cloned());
        assert!(chosen.remove(&page[0]));
    }
    // Фильтр «Новые» оставляет видимой одну отметку, остальные остаются в запросе.
    let visible: Vec<_> = first["rows"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|row| row["new"] == true && row["can_salvage"] == true)
        .map(|row| row["id"].as_str().unwrap())
        .collect();
    assert_eq!(visible, ["15"]);
    let selected: Vec<_> = chosen.into_iter().collect();
    assert_eq!(selected.len(), 10);
    assert_eq!(
        selected
            .iter()
            .filter(|n| !visible.contains(&n.as_str()))
            .count(),
        9
    );
    let cancelled = preview(&mut session, &selected);
    bag(&mut session, json!({"op":"bag"})); // Esc в просмотре
    assert_eq!(session.request(cancelled)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), initial);

    // Между просмотром и записью другая выдача уже подтверждена в том же слоте.
    let stale = preview(&mut session, &selected);
    let before = award(&store);
    let new_item = before.last.unwrap().reward.unwrap();
    assert_eq!(session.request(stale)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), before);
    let updated = bag(&mut session, json!({"op":"bag"}));
    assert!(available(&updated).contains(&new_item.id.get().to_string()));
    let confirm = preview(&mut session, &selected);
    assert_eq!(store.read().unwrap().unwrap(), before);
    let applied = bag(&mut session, confirm.clone());
    assert_eq!(applied["code"], "applied");
    let metal = before.treasury.balance().metal + 10;
    assert_eq!(applied["metal"], metal.to_string());
    assert_eq!(session.request(confirm.clone())["ok"], false);
    drop(session);

    let mut reopened = Session::open(dir.path()).unwrap();
    let saved = bag(&mut reopened, json!({"op":"bag"}));
    assert_eq!(saved["metal"], metal.to_string());
    assert_eq!(reopened.request(confirm)["ok"], false);
    let after = store.read().unwrap().unwrap();
    assert_eq!(after.revision, before.revision + 1);
    assert_eq!(after.treasury.balance().metal, metal);
    assert_eq!(
        after.treasury.balance().gold,
        before.treasury.balance().gold
    );
    assert_eq!(after.last, before.last);
    assert_eq!(after.loadouts, before.loadouts);
    assert_eq!(after.inventory.last_item_id(), new_item.id);
    for item in before.inventory.items() {
        let removed = selected.contains(&item.id().get().to_string());
        assert_eq!(after.inventory.item(item.id()), (!removed).then_some(item));
    }
}

#[test]
fn правило_после_открытия_должно_сохранить_запас_и_вернуть_только_новую_выдачу_один_раз() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    store
        .initialize(&State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap())
        .unwrap();
    let initial = award(&store);
    let old = initial.last.unwrap().reward.unwrap();
    let metal = initial.treasury.balance().metal;
    let mut session = Session::open(dir.path()).unwrap();
    let first = bag(&mut session, json!({"op":"bag"}));
    assert_eq!(first["rules"]["automatic"], false);
    let trial = bag(
        &mut session,
        json!({"op":"sort_preview","automatic":true,"gray":0,"green":1,"blue":1}),
    );
    let offer = &trial["sort_offer"];
    assert_eq!(offer["count"], 1);
    assert_eq!(offer["metal"], 1);
    assert!(
        offer["rows"]
            .as_array()
            .unwrap()
            .iter()
            .any(|row| row["id"] == old.id.get().to_string() && row["keep"] == false)
    );
    assert_eq!(store.read().unwrap().unwrap(), initial);

    bag(
        &mut session,
        json!({"op":"sort_confirm","key":offer["key"]}),
    );
    drop(session);
    let enabled = store.read().unwrap().unwrap();
    assert_eq!(enabled.revision, initial.revision + 1);
    assert!(enabled.sort_rules.automatic);
    assert_eq!(enabled.inventory, initial.inventory);
    assert_eq!(enabled.treasury, initial.treasury);
    assert_eq!(enabled.sort_history, initial.sort_history);

    // Выдача берёт только записанное правило. До возврата больше не отправляем.
    let paid = award(&store);
    let reward = paid.last.unwrap().reward.unwrap();
    assert_ne!(reward.id, old.id);
    assert_eq!(paid.revision, enabled.revision + 1 + u64::from(ENCOUNTERS));
    assert_eq!(paid.treasury.balance().metal, metal + 1);
    assert_eq!(paid.inventory.item(old.id).unwrap().issued(), old);
    assert!(paid.inventory.item(reward.id).is_none());
    assert!(paid.last.unwrap().salvaged);
    let mut reopened = Session::open(dir.path()).unwrap();
    let view = bag(&mut reopened, json!({"op":"bag"}));
    let number = reward.id.get().to_string();
    assert_eq!(view["history"].as_array().unwrap().len(), 1);
    assert_eq!(view["history"][0]["id"], number);
    assert_eq!(view["history"][0]["returned"], false);
    let request = json!({"op":"sort_return","id":number});
    let preview = bag(&mut reopened, request.clone());
    assert_eq!(preview["sort_offer"]["metal"], 1);
    assert_eq!(store.read().unwrap().unwrap(), paid);
    let confirm = json!({"op":"sort_confirm","key":preview["sort_offer"]["key"]});
    let restored = bag(&mut reopened, confirm.clone());
    assert_eq!(restored["focus_id"], number);
    assert_eq!(reopened.request(confirm)["ok"], false);
    drop(reopened);

    let mut final_session = Session::open(dir.path()).unwrap();
    let final_view = bag(&mut final_session, json!({"op":"bag"}));
    assert_eq!(final_view["history"][0]["returned"], true);
    assert_eq!(final_session.request(request)["ok"], false);
    let saved = store.read().unwrap().unwrap();
    assert_eq!(saved.revision, paid.revision + 1);
    assert_eq!(saved.treasury.balance().metal, metal);
    assert_eq!(saved.inventory.item(old.id).unwrap().issued(), old);
    assert_eq!(saved.inventory.item(reward.id).unwrap().issued(), reward);
    assert_eq!(saved.inventory.last_item_id(), reward.id);
    assert!(!saved.last.unwrap().salvaged);
}
