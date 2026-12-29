//! Один расчёт для строки древа и повторного чтения цели из отчёта.
//! Только экран развития выдаёт ключ. В профиль попадает лишь ID исследования.
mod distribution;
use super::{ACTIONS, Action, HeroId, Plan, STALE, State, Value, details, json, unavailable};
use guild_systems::{
    drops::atlas_data::{self, Offer},
    inventory::Quality,
    salvage,
    skills::focus::{Requires, Research},
    treasury::Amount,
};
use std::cell::OnceCell;

fn amount(a: Amount) -> Value {
    json!({"gold":a.gold,"metal":a.metal})
}
fn ids(nodes: &[Research]) -> Vec<&'static str> {
    nodes.iter().map(|n| n.id()).collect()
}

fn closest(s: &State, requires: Requires) -> Option<Research> {
    let mut next = requires.unmet(&s.skills)?;
    while let Some(parent) = next.action().requires().unmet(&s.skills) {
        next = parent;
    }
    Some(next)
}

fn salvage_source(s: &State, keep: &[guild_systems::ids::ItemId]) -> Option<Value> {
    // Не предлагаем автоматически даже доступный вручную возврат или цель набора.
    let item = salvage::prices(s)
        .filter(|(item, price)| {
            price.is_ok()
                && !keep.contains(&item.id())
                && !item.reforged()
                && s.sort_history.entry(item.id()).is_none()
                && !s
                    .trails
                    .company
                    .targets
                    .values()
                    .any(|t| t.found == Some(item.id()))
        })
        .map(|(item, _)| item)
        .min_by_key(|item| {
            (
                item.issued().spec.quality as u8,
                item.level(),
                item.value(),
                item.id(),
            )
        })?;
    let review = salvage::Review::new(s, &[item.id()]).ok()?;
    let name = crate::gear::item_title(item);
    Some(
        json!({"kind":"salvage","item_id":item.id().get().to_string(),"metal":review.metal(),
        "text":format!("Проверить разбор «{name}» №{} · +{} металла после подтверждения.",item.id().get(),review.metal())}),
    )
}

// Это число полных побед при неизменной выдаче, а не разрешение на серию.
pub(in crate::session) fn gold_wins(s: &State, offer: &Offer, gold: u64) -> Option<u64> {
    let v = offer.variant;
    if gold == 0
        || offer.reward.gold == 0
        || atlas_data::latest(v.route, v.difficulty)? != offer.grant
        || atlas_data::reward(offer.grant)? != offer.reward
    {
        return None;
    }
    let count = gold.div_ceil(offer.reward.gold);
    offer.wins.checked_add(count)?;
    s.treasury.wins().checked_add(count)?;
    s.treasury
        .balance()
        .gold
        .checked_add(count.checked_mul(offer.reward.gold)?)?;
    Some(count)
}

pub(super) fn route_source(s: &State, missing: Amount, approach: bool) -> Option<Value> {
    let busy = s.training_busy();
    let offer = atlas_data::variants()
        .filter_map(|v| {
            let o = Offer::with_training(
                "source",
                &s.trails.history.wins,
                v,
                s.skills.guild_drill,
                busy,
                s.skills.training,
            )
            .ok()?;
            (!o.key.is_empty()).then_some(o)
        })
        .filter(|o| {
            !approach
                || matches!(o.variant.route, 0 | 1 | 4 | 7 | 8 | 9)
                    && o.variant.difficulty == 0
                    && o.wins == 0
        })
        .min_by_key(|o| {
            if approach {
                return (0, std::cmp::Reverse(u16::from(o.variant.route)));
            }
            // При нехватке только металла предпочитаем наибольший шанс обычной вещи.
            let gray = if missing.gold == 0 {
                o.loot
                    .iter()
                    .filter(|l| l.spec.quality == Quality::Gray)
                    .map(|l| u16::from(l.percent))
                    .sum()
            } else {
                0u16
            };
            (
                missing.gold.saturating_sub(o.reward.gold),
                std::cmp::Reverse(gray),
            )
        })?;
    let v = offer.variant;
    let mut loot = Vec::new();
    for entry in &offer.loot {
        let item = s.reward_preview(entry.spec).ok()?;
        loot.push(json!({"name":crate::gear::item_title(&item),"percent":entry.percent,"base":entry.spec.base}));
    }
    let reward = offer.reward;
    let balance = s.treasury.after_victory(reward.gold).ok()?.balance();
    let bonus = balance.metal.checked_sub(s.treasury.balance().metal)?;
    let after = Amount {
        gold: missing.gold.saturating_sub(reward.gold),
        metal: missing.metal.saturating_sub(bonus),
    };
    let wins = if approach {
        None
    } else {
        gold_wins(s, &offer, missing.gold)
    };
    let mut text = format!(
        "{} · при победе +{} золота, каждому +{} опыта.",
        v.title, reward.gold, reward.experience
    );
    if bonus > 0 {
        text.push_str(&format!(" За первую победу +{bonus} металла один раз."));
    }
    if after.metal > 0 {
        text.push_str(" Металл — за отдельный разбор свободных вещей.");
    }
    Some(
        json!({"kind":"route","route_id":v.route,"difficulty":v.difficulty,
        "title":v.title,"condition":v.condition,"grant_version":offer.grant.version,
        "gold":reward.gold,"xp":reward.experience,"first_win_metal":bonus,
        "missing_after":amount(after),"gold_wins":wins,"loot":loot,"text":text}),
    )
}

#[derive(Default)]
pub(super) struct Sources {
    // Один обход склада для всего открытого древа. Между экранами не хранится.
    salvage: OnceCell<Option<Value>>,
    pub(super) keep: Vec<guild_systems::ids::ItemId>,
}
impl Sources {
    fn source(&self, s: &State, p: &Plan) -> Value {
        if p.selected() {
            return json!({"kind":"none","text":"Уже выбрано."});
        }
        if let Some(node) = closest(s, p.requires()) {
            let text = if node == Research::Training {
                super::TRAINING_REQUIRED.into()
            } else {
                format!("Сначала откройте «{}».", super::research_title(node))
            };
            return json!({"kind":"node","id":node.id(),"text":text});
        }
        let missing = p.missing();
        if !p.requires().wins_any.is_empty() && !p.ready() {
            return route_source(s,missing,true).unwrap_or_else(||json!({"kind":"none","text":"Сначала завершите доступный путь к месту исследования."}));
        }
        if missing.gold == 0
            && missing.metal > 0
            && let Some(source) = self.salvage.get_or_init(|| salvage_source(s, &self.keep))
        {
            let mut row = source.clone();
            if let Some(metal) = source["metal"].as_u64() {
                row["missing_after"] = amount(Amount {
                    gold: 0,
                    metal: missing.metal.saturating_sub(metal),
                });
            }
            return row;
        }
        if missing != Amount::default() || p.requires().first_win && s.treasury.wins() == 0 {
            return route_source(s,missing,false).unwrap_or_else(||{
                json!({"kind":"none","text":"Нет доступного маршрута. Завершите текущую вылазку."})
            });
        }
        json!({"kind":"none","text":if p.funded(){"Средств достаточно."}else{super::reason(p).unwrap_or("Смена бесплатна.")}})
    }

    pub(super) fn row(
        &self,
        s: &State,
        hero: HeroId,
        prefix: &str,
        (id, title, action): (&str, &str, Action),
    ) -> Result<Value, String> {
        let p = Plan::new(s, &s.skills, hero, action)?;
        let super::Details {
            condition,
            effect,
            sweep_pair,
        } = details(s, hero, action, p.after())?;
        let missing = p.missing();
        let cost = p.cost();
        let reason = if p.ready() && p.busy_reason().is_none() && missing != Amount::default() {
            match (missing.gold, missing.metal) {
                (0, 1) => "Нужен 1 металл.".to_owned(),
                (0, m) => format!("Не хватает металла — {m}."),
                (g, 0) => format!("Не хватает золота — {g}."),
                (g, m) => format!("Не хватает {g} золота и {m} металла."),
            }
        } else {
            super::reason(&p)
                .or(unavailable(action))
                .unwrap_or("")
                .to_owned()
        };
        let available = reason.is_empty();
        let key = if available && !prefix.is_empty() {
            format!("{prefix}:skill:{id}")
        } else {
            String::new()
        };
        let category = match action {
            Action::Reaction(_) => "reaction",
            Action::Reserve(_) => "reserve",
            Action::Secondary(_) => "secondary",
            Action::Passive(_) => "passive",
            Action::Branch(_) => "branch",
            Action::Specialize(..) => return Err(STALE.into()),
            _ => "guild",
        };
        let req = p.requires();
        let source = self.source(s, &p);
        let mut row = json!({"id":id,"category":category,"title":title,"key":key,"selected":p.selected(),
            "condition":condition,"effect":effect,"reason":reason,"available":available,
            "all_of":ids(req.all_of),"any_of":ids(req.any_of),"first_win":req.first_win,"wins_any":req.wins_any,
            "ready":p.ready(),"funded":p.funded(),"focusable":super::can_focus(s,id),
            "busy_reason":p.busy_reason().unwrap_or(""),
            "gold":cost.gold,"metal":cost.metal,"missing_gold":missing.gold,"missing_metal":missing.metal,
            "source":source["text"],"source_route":source.get("route_id"),"source_difficulty":source.get("difficulty"),
            "resource_source":source});
        if let Some(pair) = sweep_pair {
            row["sweep_pair"] = pair;
        }
        if available && !p.selected() && matches!(action, Action::Secondary(_)) {
            row["role_after"] = crate::company::identity::combat_role(p.after().secondary);
        }
        Ok(row)
    }
}

pub(super) fn focus(s: &State, hero: HeroId, id: &str, prefix: &str) -> Result<Value, String> {
    let node = Research::parse(id).ok_or(STALE)?;
    let entry = ACTIONS
        .into_iter()
        .find(|r| r.0 == id && r.2 == node.action())
        .ok_or(STALE)?;
    let mut row = Sources::default().row(s, hero, prefix, entry)?;
    let st = node.status(s);
    row["requires"] = json!({"all_of":row["all_of"],"any_of":row["any_of"],"first_win":row["first_win"],"wins_any":row["wins_any"]});
    row["cost"] = amount(st.cost);
    row["have"] = amount(st.have);
    row["missing"] = amount(st.missing);
    row["distribution"] = distribution::view(s, node);
    row["contribution"] = Value::Null;
    let fields = row.as_object_mut().ok_or(STALE)?;
    let source = fields.remove("resource_source").ok_or(STALE)?;
    fields.insert("source".into(), source);
    Ok(row)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::skills::{can_focus, suggested};
    use guild_systems::{
        campaign::{Checkpoint, FOUNDER},
        inventory::{ItemDef, ItemSpec},
        loadouts::{Loadout, Preset},
        skills::{Secondary, Selection},
        treasury::Treasury,
    };
    use std::num::NonZeroU128;
    fn state() -> State {
        State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn late() -> State {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes[1] = true;
        s.skills.studies[1] = true;
        s.treasury = Treasury::from_validated(Amount { gold: 90, metal: 9 }, 5);
        s
    }
    fn issue(s: &mut State) -> guild_systems::ids::ItemId {
        s.inventory
            .issue(ItemSpec {
                def: ItemDef::Chest,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap()
            .id
    }
    #[test]
    fn связки_должны_указывать_открытый_путь_до_выполнения_условия() {
        let mut s = state();
        s.treasury = Treasury::from_validated(Amount { gold: 24, metal: 3 }, 0);
        let row = focus(&s, FOUNDER, "pair_study", "p").unwrap();
        assert_eq!(row["requires"]["wins_any"], json!([[8, 0], [9, 0]]));
        assert_eq!(row["source"]["route_id"], 0);
        assert_eq!(row["funded"], false);
        for route in [0, 1, 4, 7] {
            let k = atlas_data::latest(route, 0).unwrap();
            s.trails.history.wins.insert(k, 1);
        }
        let row = focus(&s, FOUNDER, "pair_study", "p").unwrap();
        if atlas_data::APPROACHES_ENABLED {
            assert_eq!(row["source"]["route_id"], 9);
        } else {
            assert_eq!(row["source"]["kind"], "none");
        }
        assert_eq!(row["key"], "");
    }

    #[test]
    fn платные_строки_должны_совпасть_с_узлами_профиля() {
        let ids = ACTIONS
            .into_iter()
            .filter_map(|(id, _, a)| a.research().map(|n| (id, n)))
            .collect::<Vec<_>>();
        assert_eq!(ids, Research::ALL.map(|n| (n.id(), n)));
    }

    #[test]
    fn первая_цель_должна_давать_только_открытый_источник_без_начислений() {
        let s = state();
        let original = s.clone();
        let r = focus(&s, FOUNDER, "training", "").unwrap();
        assert_eq!(r["source"]["route_id"], 0);
        assert_eq!(r["source"]["difficulty"], 0);
        assert_eq!(r["source"]["first_win_metal"], 2);
        assert_eq!(r["source"]["missing_after"], json!({"gold":0,"metal":0}));
        assert_eq!(r["source"]["loot"][0]["percent"], 100);
        assert_eq!(r["missing"], json!({"gold":5,"metal":2}));
        assert_eq!(r["have"], json!({"gold":0,"metal":0}));
        assert_eq!(s, original);
    }
    #[test]
    fn пять_побед_должны_покрыть_золото_без_зачёта_будущих_вещей() {
        let mut s = state();
        s.skills.training = true;
        for route in 0..=2 {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(route, 0).unwrap(), 1);
        }
        s.treasury = Treasury::from_validated(Amount::default(), 3);
        let before = s.clone();
        let row = focus(&s, FOUNDER, "guild_drill", "").unwrap();
        let source = &row["source"];
        let key = atlas_data::latest(2, 1).unwrap();
        assert_eq!(row["missing"], json!({"gold":60,"metal":6}));
        assert_eq!(source["route_id"], key.route);
        assert_eq!(source["difficulty"], key.difficulty);
        assert_eq!(source["grant_version"], key.version);
        assert_eq!(
            source["condition"],
            atlas_data::get(2, 1).unwrap().condition
        );
        assert_eq!(source["xp"], 70);
        assert_eq!(source["gold"], 13);
        assert_eq!(source["gold_wins"], 5);
        assert_eq!(source["missing_after"], json!({"gold":47,"metal":6}));
        assert_eq!(s, before);
        for n in 1..=5 {
            s.treasury = s
                .treasury
                .after_victory(atlas_data::reward(key).unwrap().gold)
                .unwrap();
            let status = Research::parse("guild_drill").unwrap().status(&s);
            assert_eq!(status.missing.gold == 0, n == 5);
            assert_eq!(status.missing.metal, 6);
        }
    }

    #[test]
    fn оценка_побед_не_должна_переноситься_на_чужую_версию_награды() {
        let s = state();
        let mut o = Offer::new(
            "source",
            &s.trails.history.wins,
            atlas_data::get(0, 0).unwrap(),
            false,
            false,
        )
        .unwrap();
        assert_eq!(gold_wins(&s, &o, o.reward.gold), Some(1));
        o.grant.version = 0;
        assert_eq!(gold_wins(&s, &o, o.reward.gold), None);
    }

    #[test]
    fn отчёт_должен_вернуть_к_свежему_просмотру_без_готового_ключа() {
        let mut s = state();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        let report = suggested(&s, FOUNDER).unwrap();
        assert_eq!(report["id"], "training");
        assert_eq!(report["key"], "");
        assert_eq!(
            focus(&s, FOUNDER, "training", "new").unwrap()["key"],
            "new:skill:training"
        );
        s.treasury = s.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
        let r = focus(&s, FOUNDER, "training", "next").unwrap();
        assert_eq!(r["key"], "");
        assert_eq!(r["missing"], json!({"gold":3,"metal":2}));
    }
    #[test]
    fn подсказка_должна_предпочитать_исследование_для_текущего_приёма() {
        let mut s = late();
        s.skills.studies[1] = false;
        s.loadouts[0].set_selection(Selection {
            secondary: Some(Secondary::Sunder),
            ..Default::default()
        });
        assert_eq!(suggested(&s, FOUNDER).unwrap()["id"], "finish_study");
    }
    #[test]
    fn у_закрытой_цели_должны_быть_связи_и_ближайшее_условие() {
        let mut s = late();
        s.skills.studies[1] = false;
        let r = focus(&s, FOUNDER, "joint_study", "map").unwrap();
        assert_eq!(r["requires"]["all_of"], json!(["guild_drill"]));
        assert_eq!(
            r["requires"]["any_of"],
            json!(["rescue_study", "finish_study"])
        );
        assert_eq!(r["source"]["id"], "finish_study");
        assert_eq!(r["ready"], false);
        assert!(can_focus(&s, "joint_study"));
        assert!(!can_focus(&s, "guild_drill") && !can_focus(&s, "focus"));
    }

    #[test]
    fn при_нехватке_металла_должен_предлагаться_только_свободный_экземпляр() {
        let mut s = late();
        let reserved = issue(&mut s);
        let mut set = Loadout::empty("Запас");
        set.slots[1] = Some(reserved);
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        let free = issue(&mut s);
        let r = focus(&s, FOUNDER, "joint_study", "").unwrap();
        assert_eq!(r["reason"], "Нужен 1 металл.");
        assert_eq!(r["source"]["kind"], "salvage");
        assert_eq!(r["source"]["item_id"], free.get().to_string());
        assert_eq!(r["source"]["missing_after"], json!({"gold":0,"metal":0}));
        assert_eq!(r["funded"], false);
        assert_eq!(s.treasury.balance().metal, 9);
        s.inventory.set_pinned(free, true).unwrap();
        let next = focus(&s, FOUNDER, "joint_study", "").unwrap();
        assert_eq!(next["source"]["kind"], "route");
        assert_eq!(next["missing"]["metal"], 1);
        assert_eq!(next["source"]["missing_after"]["metal"], 1);
        assert!(next["source"]["gold_wins"].is_null());
    }
    #[test]
    fn занятость_должна_отключить_только_покупку() {
        let mut s = late();
        s.treasury = s.treasury.after_salvage(1).unwrap();
        s.active = Some(Checkpoint {
            attempt: 6,
            encounter: 1,
            completed_steps: 0,
        });
        let row = focus(&s, FOUNDER, "joint_study", "now").unwrap();
        assert_eq!(row["funded"], true);
        assert_eq!(row["available"], false);
        assert_ne!(row["busy_reason"], "");
        assert_eq!(row["key"], "");
    }
    #[test]
    fn после_обучения_должны_открыться_две_пассивки_и_два_приёма() {
        let mut s = state();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        Plan::new(&s, &s.skills, FOUNDER, Action::Training)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        let src = Sources::default();
        let available = ACTIONS
            .into_iter()
            .filter_map(|entry| {
                let r = src.row(&s, FOUNDER, "tree", entry).unwrap();
                (r["available"] == true).then_some(entry.0)
            })
            .collect::<Vec<_>>();
        assert_eq!(available, ["sweep", "brace_hit", "momentum", "vigor"]);
    }

    #[test]
    fn примерка_должна_показать_будущую_роль_только_при_доступной_смене() {
        let mut s = state();
        let src = Sources::default();
        let row = |s: &State, id: &str| {
            let entry = ACTIONS.into_iter().find(|r| r.0 == id).unwrap();
            src.row(s, FOUNDER, "tree", entry).unwrap()
        };
        assert!(row(&s, "sweep").get("role_after").is_none());
        s.skills.training = true;
        assert_eq!(row(&s, "sweep")["role_after"]["id"], "sweeper");
        assert_eq!(row(&s, "brace_hit")["role_after"]["id"], "defender");
        assert!(row(&s, "momentum").get("role_after").is_none());
        assert_eq!(
            crate::company::identity::role(&s, FOUNDER)["id"],
            "swordsman"
        );
        Plan::new(&s, &s.skills, FOUNDER, Action::Secondary(Secondary::Sweep))
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert!(row(&s, "sweep").get("role_after").is_none());
        assert_eq!(crate::company::identity::role(&s, FOUNDER)["id"], "sweeper");
    }
}
