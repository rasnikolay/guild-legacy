//! Снимки одного предложения карты. Обе примерки начинают с исходного имущества.
use crate::arena::{Plan, Scenario};
use guild_systems::{
    campaign::{ENCOUNTERS, State},
    drops::atlas_data::Offer,
    formation::Slots,
    ids::HeroId,
    loadouts::{self, Context, Preset},
};
use serde_json::{Value, json};
const STALE: &str = "Обновите маршрут, строй и выбранный зал.";

pub fn view(
    s: &State,
    offer: &Offer,
    slots: Slots,
    hero: HeroId,
    room: u8,
) -> Result<Value, String> {
    if !(1..=ENCOUNTERS).contains(&room) || !slots.contains(&Some(hero)) {
        return Err(STALE.into());
    }
    let d = offer.select(&offer.key).ok_or(STALE)?;
    let fresh = Offer::with_training(
        "compare",
        &s.trails.history.wins,
        offer.variant,
        s.skills.guild_drill,
        s.training_busy(),
        s.skills.training,
    )?;
    if fresh.select(&fresh.key) != Some(d) {
        return Err(STALE.into());
    }
    let scenario = Scenario::for_departure(d)?.with_tactics();
    let locks = s.locks()?;
    let roster = s.roster()?;
    let (formation, _) = locks.prepare(&roster, &s.inventory, slots)?;
    let index = s
        .loadouts
        .iter()
        .position(|p| p.owner() == hero)
        .ok_or(STALE)?;
    let busy = locks.busy();
    let context = Context {
        hero,
        generation: 0,
        revision: s.revision,
        busy_heroes: busy.heroes,
        busy_items: busy.items,
    };
    let column = |preset| -> Result<Value, String> {
        let mut draft = s.clone();
        let sets = &mut draft.loadouts[index];
        let preview = sets
            .preview(preset, &draft.inventory, context)
            .map_err(loadouts::message)?;
        sets.confirm(preview, &mut draft.inventory, context)
            .map_err(loadouts::message)?;
        sets.activate(preset);
        draft.skills.validate_roster(&draft.loadouts, &roster)?;
        let members = super::members(&roster, &draft.inventory, &draft.loadouts, &formation)?;
        // Сравнение использует исходные формулы без продвижения часов и генератора похода.
        let plan = Plan::with_scenario(scenario.clone(), room, 1, &formation, members)?
            .with_specializations(super::specialties::choices(&draft, &formation)?)?
            .with_pairs(super::pairs::choices(&draft, &formation)?)?
            .with_reserves(super::options::reserves(&draft, &formation)?)?
            .with_reactions(super::options::reactions(&draft, &formation)?)?;
        Ok(json!(plan.comparison(hero)?))
    };
    let sets=[Preset::First,Preset::Second].map(|p|{
 let set=s.loadouts[index].get(p);
 let mut row=json!({"name":set.name,"preset":p as usize,"items":super::set_items(&s.inventory,set),"skills":super::set_skills(set),"reason":""});
 match column(p){Ok(value)=>row["preview"]=value,Err(e)=>row["reason"]=json!(e)}
 row
 });
    Ok(
        json!({"hero_id":hero.get().to_string(),"room":room,"route_id":d.key.route,"difficulty":d.key.difficulty,"sets":sets}),
    )
}
#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        drops::{self, atlas_data},
        loadouts::Loadout,
        skills::{Passive, Secondary, Selection},
    };
    const SOLO: Slots = [Some(FOUNDER), None, None, None, None];
    fn example() -> (State, Offer) {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(FOUNDER, blade.id).unwrap();
        for (p, name, a, b) in [
            (Preset::First, "Размах", Secondary::Sweep, Passive::Momentum),
            (
                Preset::Second,
                "Заслон",
                Secondary::BraceHit,
                Passive::Vigor,
            ),
        ] {
            let mut set = Loadout::capture(name, s.inventory.equipped(FOUNDER).unwrap());
            set.selection = Selection {
                secondary: Some(a),
                passive: Some(b),
                branch: None,
            };
            s.loadouts[0].save(p, set, &s.inventory).unwrap();
        }
        let offer = Offer::with_training(
            "m",
            &s.trails.history.wins,
            atlas_data::get(6, 0).unwrap(),
            false,
            false,
            true,
        )
        .unwrap();
        (s, offer)
    }
    #[test]
    fn один_клинок_должен_дать_два_прогноза_без_смены_набора() {
        let (s, o) = example();
        let before = s.clone();
        let v = view(&s, &o, SOLO, FOUNDER, 1).unwrap();
        for (i, h, max, damage) in [
            (0usize, 27, 30, json!([12, 6])),
            (1, 34, 35, json!([11, 0])),
        ] {
            let p = &v["sets"][i]["preview"];
            assert_eq!(p["max_hp"], max);
            assert_eq!(p["exchange"]["damage"], damage);
            assert_eq!(p["exchange"]["hp_after_pair"], h);
        }
        assert_eq!(s, before);
    }
    #[test]
    fn пустой_набор_не_должен_мешать_первому() {
        let (mut s, o) = example();
        s.loadouts[0]
            .save(Preset::Second, Loadout::empty("Другой"), &s.inventory)
            .unwrap();
        let v = view(&s, &o, SOLO, FOUNDER, 2).unwrap();
        assert!(v["sets"][0]["preview"].is_object());
        assert!(v["sets"][0]["preview"].get("exchange").is_none());
        assert_ne!(v["sets"][1]["reason"], "");
        assert!(v["sets"][1].get("preview").is_none());
    }
    #[test]
    fn закрытый_путь_не_должен_принять_прежний_ключ() {
        let (mut s, o) = example();
        s.skills.training = false;
        assert!(view(&s, &o, SOLO, FOUNDER, 1).is_err());
    }
}
