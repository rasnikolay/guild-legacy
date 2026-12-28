use super::*;
use crate::session::{atlas, runs::observation::Watch};
use guild_systems::{
    loadouts::{Loadout, Preset},
    skills::Selection,
};

fn chosen(shift: bool) -> (State, Watch) {
    let mut s = recruited();
    s = s
        .apply(
            s.revision,
            Command::Equip(s.last.unwrap().reward.unwrap().id),
        )
        .unwrap()
        .unwrap();
    s.skills.training = true;
    let mut set = Loadout::capture("Тест", s.inventory.equipped(FOUNDER).unwrap());
    set.selection = Selection::from_ids([1, 0, 0]).unwrap();
    s.loadouts[0].set_selection(set.selection);
    s.loadouts[0]
        .save(Preset::First, set, &s.inventory)
        .unwrap();
    let route = guild_systems::drops::atlas_data::get(1, 0).unwrap();
    let key = atlas::offer(&s, "watch", route).unwrap().key;
    let slots = ["1", "", "2", "", ""].map(str::to_string);
    let (offer, f, id) = atlas::comparison_input(&s, "watch", &key, slots.clone(), "1").unwrap();
    let w = Watch::select(&s, &offer, f.slots(), id, 1, 0).unwrap();
    let mut slots = slots;
    if shift {
        slots.swap(2, 3);
    }
    let cmd = atlas::depart(&s, "watch", &key, Some(slots)).unwrap();
    (s.apply(s.revision, cmd).unwrap().unwrap(), w)
}

#[test]
fn выбранный_зал_должен_появиться_только_после_подтверждения_своей_попытки() {
    let (s, w) = chosen(false);
    let n = s.sequence();
    let mut live = Live::restore(&s).unwrap();
    live.memory.watch = Some(w);
    live.memory.bind(&s);
    // Просмотр второй группы и его отмена не должны стереть уже отправленную.
    live.memory.watch = Some(chosen(true).1);
    live.memory.cancel_unbound();
    for _ in 0..500 {
        if live.pulse(&s, 1).unwrap()["settle"] == true {
            break;
        }
    }
    let next = live.settle(&s).unwrap();
    let bytes = encode(&next).unwrap();
    let mut view = json!({});
    live.memory.attach(n, n, &mut view);
    assert_eq!(view, json!({}));
    live.memory.confirm(&next);
    live.memory.attach(n, n + 1, &mut view);
    assert_eq!(view, json!({}));
    live.memory.attach(n, n, &mut view);
    let battle = &view["watched_room"]["battle"];
    assert_eq!(battle["sweep_pair"]["same_plan"], true);
    assert_eq!(battle["sweep_pair"]["attempt_id"], n.to_string());
    assert_eq!(battle["sweep_pair"]["watched_preset"], 0);
    assert_eq!(battle["sweep_pair"]["hits"].as_array().unwrap().len(), 2);
    assert!(battle["volley_remaining"].is_array());
    assert!(battle["volley_hits"].is_array());
    assert_eq!(view["last_room"], view["watched_room"]);
    assert!(encode(&next).unwrap() == bytes);
}

#[test]
fn сдвиг_без_смены_очерёдности_должен_снять_привязку() {
    let (s, w) = chosen(true);
    let mut live = Live::restore(&s).unwrap();
    live.memory.watch = Some(w);
    live.memory.bind(&s);
    let n = s.sequence();
    for _ in 0..500 {
        if live.pulse(&s, 1).unwrap()["settle"] == true {
            break;
        }
    }
    let next = live.settle(&s).unwrap();
    live.memory.confirm(&next);
    let mut view = json!({});
    live.memory.attach(n, n, &mut view);
    assert!(view["last_room"].is_object());
    assert!(view["watched_room"].is_null());
}
