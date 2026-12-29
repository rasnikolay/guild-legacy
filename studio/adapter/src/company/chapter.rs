//! Победы принадлежат гильдии. Состав и исход относятся к конкретной попытке.
use guild_systems::{
    campaign::{FOUNDER, State},
    drops::atlas_data,
    formation::Formation,
    skills::{Branch, focus::Research},
};
use serde_json::{Value, json};

struct ResultRow {
    won: bool,
    vaults: bool,
    founder: Option<bool>,
}

fn outcome(s: &State, attempt: u64) -> Option<ResultRow> {
    let company = &s.trails.company;
    let present = |team: &Formation| team.participants().any(|id| id == FOUNDER);
    let (end, key, founder) = if let Some(end) = s.last.filter(|end| end.attempt == attempt) {
        (
            end,
            s.trails.last_key()?,
            company.last_team.as_ref().map(|(team, _)| present(team)),
        )
    } else {
        let row = company
            .previous
            .iter()
            .find(|row| row.end.attempt == attempt)?;
        (row.end, row.key, Some(present(&row.team.0)))
    };
    Some(ResultRow {
        won: end.reward.is_some(),
        vaults: (key.route, key.difficulty) == (0, 0),
        founder,
    })
}

// Те же строки, что в развитии, без ключей. У каждого героя свой выбор,
// поэтому общая история остаётся доступной и при занятости соседа.
fn help(s: &State, intro: &str) -> Option<Value> {
    use guild_systems::skills::{Action, Secondary};
    let mut heroes = serde_json::Map::new();
    'hero: for hero in s.roster().ok()?.heroes() {
        let row = crate::session::Session::path_rows(s, hero.id, Vec::new());
        let mut selected = String::new();
        let mut actions = Vec::new();
        for skill in [Secondary::Cover, Secondary::Mend] {
            let Ok(option) = row(Action::Secondary(skill)) else {
                continue 'hero;
            };
            if option["busy_reason"] != "" || option["gold"] != 0 || option["metal"] != 0 {
                continue 'hero;
            }
            let id = option["id"].as_str()?.to_owned();
            if option["selected"] == true {
                selected = id;
            } else if option["available"] == true {
                actions.push(id);
            } else {
                continue 'hero;
            }
        }
        if !actions.is_empty() {
            heroes.insert(
                hero.id.get().to_string(),
                json!({"selected":selected,"action_ids":actions}),
            );
        }
    }
    if heroes.is_empty() {
        return None;
    }
    let text = format!(
        "{intro}\n\nУченик спрашивает «Дорогу до ворот я нарисовал. А как показать, кто кому помог?»"
    );
    Some(json!({"text":text,"heroes":heroes}))
}

// Покупки общие для гильдии. Их порядок и выбор конкретного героя здесь неизвестны.
fn lesson(s: &State, text: &mut String, yard: bool) -> (&'static str, Value, Option<Value>) {
    let training = Research::Training.status(s);
    let watch = Research::Watch.status(s);
    let infirmary = Research::Infirmary.status(s);
    let actions: Vec<_> = [
        (Research::Training, training),
        (Research::Watch, watch),
        (Research::Infirmary, infirmary),
    ]
    .into_iter()
    .filter(|(_, status)| status.ready && !status.selected)
    .map(|(node, _)| node.id())
    .collect();

    let personal = if yard
        && training.selected
        && watch.selected
        && infirmary.selected
        && super::support::ENABLED
    {
        help(s, text)
    } else {
        None
    };
    text.push_str("\n\nВ учебном кругу у ученика выбивают из рук деревянный меч. Двор рукоплещет. Прижав ушибленную кисть к груди, ученик тихо спрашивает «А завтра вы с кем будете тренироваться?»\n\n");
    let (summary, answer) = match (watch.selected, infirmary.selected) {
        (true, true) => (
            "Теперь здесь хлопают, когда оба снова поднимают мечи.",
            "У помоста стоят стойка для парных упражнений и скамья с перевязью. Теперь здесь хлопают, когда оба снова поднимают мечи.",
        ),
        (true, false) => (
            "Стойка для пар готова. В лазарете можно научиться лечить раны.",
            "У помоста поставили стойку для парных упражнений. Один замахивается, другой учится прикрывать товарища. А если удар уже пришёлся по руке? В лазарете учат возвращать в строй.",
        ),
        (false, true) => (
            "У помоста скамья с перевязью. Научите пару прикрывать друг друга.",
            "У помоста появилась скамья с перевязью. Ученик снова берётся за рукоять. «А можно успеть до удара?» В Школе Стража учат прикрывать товарища.",
        ),
        (false, false) if !training.selected => (
            "Ученик выронил меч. Откройте первые умения для гильдии.",
            crate::progress::TRAINING_REQUIRED,
        ),
        (false, false) => (
            "Выберите первый урок для пар. Успеть до удара или вернуть в строй?",
            "Какой урок провести для пар? «Успеть до удара» — Школа Стража. «Вернуть в строй» — Лазарет. Можно освоить оба урока.",
        ),
    };
    text.push_str(answer);
    (
        summary,
        json!({"training":training.selected,"watch":watch.selected,
        "infirmary":infirmary.selected,"action_ids":actions}),
        personal,
    )
}

// Владение сохраняется при смене набора. По нему нельзя установить порядок
// действий, конкретный зал или то, был ли приём основным либо резервным.
fn signal(s: &State) -> Option<Value> {
    let roster = s.roster().ok()?;
    let credited = |branch| {
        roster
            .heroes()
            .iter()
            .filter(|hero| s.skills.branch_mastery(hero.id, branch) > 0)
            .map(|hero| hero.id.get().to_string())
            .collect::<Vec<_>>()
    };
    let sweep = credited(Branch::Assault);
    let brace = credited(Branch::Defense);
    let ready = sweep.iter().any(|a| brace.iter().any(|b| a != b));
    let (summary, text) = if ready {
        ("Два героя научились отвечать друг другу.",
         "На долгий звон из тумана пришёл короткий стук. Ученик отодвинул засов. Эхо так не умеет.".to_owned())
    } else {
        let prompt = match (sweep.is_empty(), brace.is_empty()) {
            (false, false) => "Оба сигнала знакомы одному герою. Кто ответит?",
            (false, true) => "Другому герою нужно применить Защитный удар.",
            (true, false) => "Другому герою нужно применить Размах.",
            (true, true) => "Нужны два разных героя.",
        };
        let text = format!(
            "«Вчера я открыл ворота собственному эху, — признаётся ученик. — А если отвечать по-другому?»\nРазмах даёт долгий звон, Защитный удар — короткий стук. {prompt}\nВ «Развитии» бесплатно выберите приём. Через «Все пути» → «Изменить строй» отправьте героя в поход. Нужен зачёт в завершённом зале."
        );
        (prompt, text)
    };
    Some(
        json!({"title":"Ответ у ворот","text":text,"summary":summary,
        "ready":ready,"sweep_ids":sweep,"brace_hit_ids":brace}),
    )
}

pub fn view(s: &State, attempt: Option<u64>) -> Value {
    let trails = &s.trails;
    let wins = trails.completed(0, 0);
    let result = attempt
        .or_else(|| s.last.map(|end| end.attempt))
        .and_then(|n| outcome(s, n));
    let founder_present = attempt.and_then(|_| result.as_ref()?.founder);
    let retreat = result.as_ref().is_some_and(|r| !r.won);
    let first = wins == Some(1)
        && result
            .as_ref()
            .is_some_and(|r| r.won && r.vaults && r.founder.is_some());
    let fork = trails.unlocked(1, 0) && trails.completed(1, 0).is_some_and(|n| n > 0);
    let done = |route| {
        fork && trails.unlocked(route, 0) && trails.completed(route, 0).is_some_and(|n| n > 0)
    };
    let (left, right) = (done(2), done(7));
    let (stage, title, candidates): (_, _, &[u8]) = if fork {
        match (left, right) {
            (false, false) => ("promises", "Два обещания", &[2, 7]),
            (true, false) => ("eyes", "Чужими глазами", &[7]),
            (false, true) => ("eyes", "Чужими глазами", &[2]),
            (true, true) => ("complete", "Завтрашний урок", &[]),
        }
    } else if wins == Some(0) {
        ("vaults", "Первая черта", &[0])
    } else {
        ("pass", "С той стороны ворот", &[1])
    };
    let routes: Vec<_> = candidates
        .iter()
        .copied()
        .filter(|&r| trails.unlocked(r, 0) && trails.completed(r, 0) == Some(0))
        .filter_map(|r| atlas_data::get(r, 0))
        .collect();
    let next = match routes.as_slice() {
        [one] => Some(one.route),
        _ => None,
    };
    let outcome_text = match (founder_present, result.as_ref()) {
        (Some(_), Some(row)) if row.won => "Отряд победил.",
        (Some(_), Some(_)) => "Отряд отступил.",
        _ => "",
    };
    let mut text = match (next, retreat, first) {
        _ if fork && left && right => "Две белые стрелки сошлись над воротами крышей. Под ними знакомая подпись и приписка «Я хотел, чтобы вы нашли дорогу ко мне. Теперь и я найду её к вам».".to_owned(),
        _ if fork && (left || right) => "Одна линия дошла до порога. На второй вместо стрелки моё имя. А если меня не будет у ворот?".to_owned(),
        _ if fork => {
            let party = match s.trails.company.companions.len() {
                0 => "Приём двух спутников бесплатный. ",
                1 => "Ещё одного героя можно принять бесплатно. ",
                _ => "",
            };
            format!("На створках две записки одним почерком. На каждой «Пойду с вами». Ниже подпись — {}. «Как мне идти по обеим дорогам сразу?» Ведите один отряд по очереди. Основатель может остаться дома. {party}Если героев трое, отправьте пару по одной дороге, затем одиночку по другой.",s.founder)
        }
        (Some(0), true, _) => "Отряд отступил. На воротах пока только черта порога. Во дворе снова собирают отряд.".to_owned(),
        (Some(0), false, _) => format!("«Проложу дорогу, по которой другие смогут вернуться домой», — обещает {} у ворот. На схеме пока только черта порога.",s.founder),
        (Some(1), true, _) => "Отряд отступил. У порога стрелку видно, издалека — ещё нет.".to_owned(),
        (Some(1), _, true) if attempt.is_none() => "На полях схемы знакомый почерк. «Я обещал дорогу домой. А как увидеть её с той стороны?» На внешней створке белая стрелка ведёт к порогу.".to_owned(),
        (Some(1), _, true) => "От черты порога на воротах протянулась дорога через три зала. Теперь по ней может выйти следующий отряд.".to_owned(),
        (_, true, _) => "Отряд отступил. На воротах осталась отметка пройденного пути.".to_owned(),
        _ => "На воротах отмечен пройденный путь.".to_owned(),
    };
    if let [route] = routes.as_slice() {
        if next == Some(0) {
            text.push_str(&format!(" Пройдите три зала пути «{}».", route.title));
        } else {
            text.push_str(&format!(" Дальше открыт путь «{}».", route.title));
        }
    } else if routes.is_empty() && stage != "complete" {
        text.push_str(" Выберите дальнейший маршрут.");
    }
    let mut extra = None;
    let summary = match (stage, routes.as_slice()) {
        ("complete", _) => {
            let (summary, data, personal) = lesson(s, &mut text, attempt.is_none());
            extra = Some((data, personal));
            summary.to_owned()
        }
        ("vaults", [_]) if retreat => {
            "Отряд отступил. Соберите его снова и пройдите три зала.".into()
        }
        ("vaults", [_]) => {
            "На воротах пока только черта порога. Пройдите три зала первого пути.".into()
        }
        ("pass", [route]) => format!(
            "Дорога к воротам отмечена. Следующий путь — «{}».",
            route.title
        ),
        ("promises", [_, _]) => {
            "Отправьте отряд по одной дороге, затем соберите отряд для другой.".into()
        }
        ("eyes", [route]) => format!(
            "Одна дорога пройдена. Осталось пройти путь «{}».",
            route.title
        ),
        _ => "Выберите доступный путь на карте.".into(),
    };
    let routes = routes
        .iter()
        .map(|r| json!({"route_id":r.route,"difficulty":r.difficulty,"title":r.title}))
        .collect::<Vec<_>>();
    let role = super::identity::role(s, FOUNDER);
    let mut briefing = json!({"summary":summary,"founder_id":FOUNDER.get().to_string(),"name":s.founder,
        "level":s.progress.level().to_string(),"active_specialty":role["active_specialty"].as_str().unwrap_or_default(),
        "role":role,"founder_present":founder_present,"stage":stage,"title":title,"text":text,
        "routes":routes,"left_done":left,"right_done":right,"outcome_text":outcome_text,
        "next_route_id":next,"difficulty":0});
    if let Some((data, personal)) = extra {
        if let Some(choices) = personal {
            briefing["help"] = choices;
        }
        if data["training"] == true
            && let Some(current) = signal(s)
        {
            briefing["signal"] = current;
        }
        briefing["lesson"] = data;
    }
    briefing
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::Command, ids::HeroId, room::Summary, roster::company::Change};

    fn new() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "Лада").unwrap()
    }

    fn step(s: &State, cmd: Command) -> State {
        s.apply(s.revision, cmd).unwrap().unwrap()
    }

    fn trip(s: &State, hero: HeroId, won: bool) -> State {
        finish(send(s, hero, 0), won)
    }

    fn send(s: &State, hero: HeroId, route: u8) -> State {
        use guild_systems::campaign::mission::Mission;
        let mission = Mission::new(atlas_data::Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: s.trails.completed(route, 0).unwrap(),
            goal: None,
        })
        .unwrap();
        step(
            s,
            Command::Dispatch(mission, [None, Some(hero), None, None, None]),
        )
    }

    fn finish(s: State, won: bool) -> State {
        finish_with(s, won, [1, 0, 0, 0])
    }

    fn finish_with(mut s: State, won: bool, first: [u32; 4]) -> State {
        for i in 0..if won { 3 } else { 1 } {
            s = room(&s, won, if i == 0 { first } else { [1, 0, 0, 0] });
        }
        s
    }

    fn room(s: &State, won: bool, useful: [u32; 4]) -> State {
        use guild_systems::room::{Fatal, Impact, ThreatReport};
        let hero = s.run().unwrap().formation.participants().next().unwrap();
        step(
            s,
            Command::TeamReport {
                point: s.active.unwrap(),
                won,
                steps: 30,
                reports: vec![(
                    hero,
                    Summary {
                        hero_hp: if won { 30 } else { 0 },
                        damage_taken: if won { 0 } else { 30 },
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful,
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Impact {
                        contacts: 1,
                        hp_loss: if won { 0 } else { 30 },
                        ..Default::default()
                    },
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: (!won).then(|| Fatal {
                        actor_id: 1,
                        action_id: 1,
                        tick: 20,
                        threat: "pressure".into(),
                        phase: "opening".into(),
                    }),
                }],
                healing: vec![[0; 4]],
                school_uses: vec![[0; 2]],
            },
        )
    }

    fn at_gate() -> State {
        let s = trip(&new(), FOUNDER, true);
        let pass = view(&s, None);
        assert_eq!(pass["routes"].as_array().unwrap().len(), 1);
        assert_eq!(pass["routes"][0]["route_id"], 1);
        finish(send(&s, FOUNDER, 1), true)
    }

    fn courtyard() -> State {
        let one = finish(send(&at_gate(), FOUNDER, 2), true);
        let mut s = trip(&finish(send(&one, FOUNDER, 7), true), FOUNDER, true);
        use guild_systems::treasury::{Amount, Treasury};
        s.treasury = Treasury::from_validated(Amount { gold: 30, metal: 5 }, s.treasury.wins());
        s.validate().unwrap();
        s
    }

    fn preview(s: &State, node: Research) -> Command {
        let plan = guild_systems::skills::Plan::new(s, &s.skills, FOUNDER, node.action()).unwrap();
        Command::Skill(Box::new(plan))
    }

    mod joint {
        use super::*;
        use guild_systems::{
            loadouts::{Plan as Set, Preset},
            skills::{
                Action, Plan,
                Secondary::{self, BraceHit, Sweep},
            },
        };

        fn trained() -> (State, HeroId) {
            let other = HeroId::new(2).unwrap();
            let mut s = step(&courtyard(), Command::Company(Change::Join(other)));
            s.founder = crate::company::identity::name(&s.trails.company.companions[0]).to_owned();
            (step(&s, preview(&s, Research::Training)), other)
        }

        fn choose(s: &State, hero: HeroId, skill: Secondary) -> Command {
            Command::Skill(Box::new(
                Plan::new(s, &s.skills, hero, Action::Secondary(skill)).unwrap(),
            ))
        }

        #[test]
        fn подсказка_должна_заменять_только_первое_место_приёма() {
            use crate::{library::Library, session::Session};
            use guild_systems::skills::Selection;
            for (second, id) in [(4, "mend"), (3, "cover")] {
                let (mut s, _) = trained();
                s.skills.schools.nodes[0] = true;
                s.skills.support.infirmary = true;
                s.loadouts[0].set_selection(
                    Selection::default()
                        .with_slots([1, 2, second, 0, 0])
                        .unwrap(),
                );
                let root = tempfile::tempdir().unwrap();
                let library = Library::open(root.path()).unwrap();
                library.insert_next("next-1", &s).unwrap();
                library.select("next-1").unwrap();
                let mut session = Session::open(root.path()).unwrap();
                let read = session.request(json!({"op":"progress"}));
                let row = read["view"]["skills"]["actions"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|r| r["id"] == id)
                    .unwrap();
                let preview = session.request(json!({"op":"skill_preview","key":row["key"]}));
                let key = &preview["view"]["skill_offer"]["key"];
                let saved = session.request(json!({"op":"confirm","key":key}));
                assert_eq!(saved["ok"], true);
                assert_eq!(saved["view"]["battle_set"]["slots"][1], id);
                assert_eq!(
                    saved["view"]["battle_set"]["slots"][2],
                    read["view"]["battle_set"]["slots"][2]
                );
                let mut opened = Session::open(root.path()).unwrap();
                let after = opened.request(json!({"op":"progress"}));
                assert_eq!(
                    after["view"]["battle_set"]["slots"],
                    saved["view"]["battle_set"]["slots"]
                );
                assert_eq!(
                    saved["home"]["briefing"]["help"]["heroes"]["1"].is_null(),
                    second == 4
                );
                assert_eq!(after["view"]["skills"]["secondary"], id);
                assert_eq!(
                    after["view"]["skills"]["actions"]
                        .as_array()
                        .unwrap()
                        .iter()
                        .filter(|r| r["category"] == "secondary" && r["selected"] == true)
                        .count(),
                    2
                );
            }
        }

        #[test]
        fn личные_переходы_должны_различать_тёзок_и_сохранять_выбор_до_подтверждения() {
            let (mut s, other) = trained();
            s.skills.schools.nodes[0] = true;
            assert!(view(&s, None).get("help").is_none());
            s.skills.support.infirmary = true;
            let before = view(&s, None);
            let request = choose(&s, other, Secondary::Mend);
            assert_eq!(view(&s, None), before);
            let next = step(&s, request);
            let home = view(&next, None);
            assert_eq!(home["lesson"]["action_ids"], json!([]));
            assert_eq!(
                home["help"]["heroes"]["1"],
                json!({"selected":"","action_ids":["cover","mend"]})
            );
            assert_eq!(
                home["help"]["heroes"]["2"],
                json!({"selected":"mend","action_ids":["cover"]})
            );
            assert_eq!(
                home["help"]["text"]
                    .as_str()
                    .unwrap()
                    .matches("кто кому помог")
                    .count(),
                1
            );
            assert_eq!(next.treasury, s.treasury);
            assert!(
                view(&next, Some(next.last.unwrap().attempt))
                    .get("help")
                    .is_none()
            );
            let swapped = step(&next, choose(&next, other, Secondary::Cover));
            assert_eq!(
                view(&swapped, None)["help"]["heroes"]["2"],
                json!({"selected":"cover","action_ids":["mend"]})
            );
        }

        #[test]
        fn личные_переходы_должны_сняться_при_занятости_и_отклонить_старое_подтверждение() {
            let (mut s, other) = trained();
            s.skills.schools.nodes[0] = true;
            s.skills.support.infirmary = true;
            let request = choose(&s, other, Secondary::Cover);
            let neighbor = send(&s, FOUNDER, 1);
            let home = view(&neighbor, None);
            assert!(home["help"]["heroes"].get("1").is_none());
            assert!(home["help"]["heroes"]["2"].is_object());
            assert!(neighbor.apply(neighbor.revision, request).is_err());
            let busy = send(&neighbor, other, 2);
            let all = view(&busy, None);
            assert!(all.get("help").is_none());
            assert_eq!(all["text"], home["text"]);
        }

        const LONG: [u32; 4] = [0, 0, 1, 0];
        const SHORT: [u32; 4] = [0, 0, 0, 1];

        #[test]
        fn два_зачёта_одного_героя_и_отмена_не_должны_завершать_общее_дело() {
            let (s, other) = trained();
            let s = step(&s, choose(&s, FOUNDER, Sweep));
            let s = finish_with(send(&s, FOUNDER, 1), true, LONG);
            let s = step(&s, choose(&s, FOUNDER, BraceHit));
            let s = finish_with(send(&s, FOUNDER, 2), true, SHORT);
            let before = view(&s, None);
            assert_eq!(before["signal"]["sweep_ids"], json!(["1"]));
            assert_eq!(before["signal"]["brace_hit_ids"], json!(["1"]));
            assert_eq!(before["signal"]["ready"], false);
            drop(choose(&s, other, BraceHit));
            assert_eq!(view(&s, None), before);
            let s = step(&s, choose(&s, other, BraceHit));
            let idle = finish(send(&s, other, 1), true);
            assert_eq!(view(&idle, None)["signal"], before["signal"]);
            let credited = finish_with(send(&idle, other, 1), true, SHORT);
            assert_eq!(view(&credited, None)["signal"]["ready"], true);
        }

        #[test]
        fn тёзки_должны_получить_общий_результат_из_двух_групп_в_любом_порядке() {
            let (s, other) = trained();
            let s = step(&s, choose(&s, FOUNDER, Sweep));
            let s = step(&s, choose(&s, other, BraceHit));
            for (a, b, first, second) in
                [(FOUNDER, other, LONG, SHORT), (other, FOUNDER, SHORT, LONG)]
            {
                let sent = send(&send(&s, b, 1), a, 2);
                let n = sent.active.unwrap().attempt;
                let half = finish_with(sent, true, first);
                let earlier = view(&half, Some(n));
                assert_eq!(earlier["signal"]["ready"], false);
                let done = finish_with(half, true, second);
                let home = view(&done, None);
                let archived = view(&done, Some(n));
                assert_eq!(home["signal"]["sweep_ids"], json!(["1"]));
                assert_eq!(home["signal"]["brace_hit_ids"], json!(["2"]));
                assert_eq!(home["signal"]["ready"], true);
                assert_eq!(archived["signal"], home["signal"]);
                assert_eq!(archived["founder_present"], a == FOUNDER);
                assert_eq!(archived["outcome_text"], earlier["outcome_text"]);
                assert_eq!(home["lesson"], earlier["lesson"]);
            }
        }

        #[test]
        fn завершённый_зал_должен_обновить_двор_до_выплаты() {
            let (s, other) = trained();
            let s = step(&s, choose(&s, FOUNDER, Sweep));
            let s = finish_with(send(&s, FOUNDER, 1), true, LONG);
            let s = step(&s, choose(&s, other, BraceHit));
            let sent = send(&s, other, 2);
            assert_eq!(view(&sent, None)["signal"]["ready"], false);
            let next = room(&sent, true, SHORT);
            assert_eq!(next.active.unwrap().encounter, 2);
            assert_eq!(next.treasury, sent.treasury);
            assert_eq!(view(&next, None)["signal"]["ready"], true);
        }

        #[test]
        fn смена_набора_и_возврат_к_кампании_должны_сохранить_только_её_зачёты() {
            let mut old = courtyard();
            old.campaign = std::num::NonZeroU128::new(2).unwrap();
            assert!(view(&old, None).get("signal").is_none());
            let (s, other) = trained();
            let s = step(&s, choose(&s, FOUNDER, Sweep));
            let s = finish_with(send(&s, FOUNDER, 1), true, LONG);
            let s = step(&s, choose(&s, other, BraceHit));
            let s = finish_with(send(&s, other, 2), true, SHORT);
            let expected = view(&s, None)["signal"].clone();
            assert_eq!(expected["ready"], true);
            let set = Set::new(&s, FOUNDER, Preset::First, None).unwrap();
            let changed = step(&s, Command::Loadout(Box::new(set)));
            assert_ne!(view(&s, None)["role"], view(&changed, None)["role"]);
            let back = trip(&changed, FOUNDER, true);
            let bytes = crate::wire::encode(&back).unwrap();
            let read = |data: &[u8]| view(&crate::wire::decode(data).unwrap(), None);
            assert_eq!(read(&bytes)["signal"], expected);
            assert!(
                read(&crate::wire::encode(&old).unwrap())
                    .get("signal")
                    .is_none()
            );
            assert_eq!(read(&bytes)["signal"], expected);
        }
    }

    #[test]
    fn урок_должен_предложить_тренировку_только_после_завершения_путей() {
        let start = view(&new(), None);
        assert!(start["summary"].as_str().unwrap().contains("три зала"));
        assert!(start.get("lesson").is_none());
        let shown = view(&courtyard(), None);
        assert_eq!(shown["lesson"]["action_ids"], json!(["training"]));
        assert_eq!(shown["lesson"]["training"], false);
        assert!(shown["text"].as_str().unwrap().contains("завтра"));
    }

    #[test]
    fn урок_должен_сохранить_обе_возможности_при_отмене_и_оставить_неоплаченную_после_выбора() {
        use guild_systems::treasury::Amount;
        let s = courtyard();
        let trained = step(&s, preview(&s, Research::Training));
        assert_eq!(trained.treasury.balance(), Amount { gold: 25, metal: 3 });
        let before = view(&trained, None);
        assert_eq!(
            before["lesson"]["action_ids"],
            json!(["watch", "infirmary"])
        );
        for (first, second, metal) in [
            (Research::Watch, Research::Infirmary, 0),
            (Research::Infirmary, Research::Watch, 1),
        ] {
            drop(preview(&trained, first));
            assert_eq!(view(&trained, None), before);
            let one = step(&trained, preview(&trained, first));
            let shown = view(&one, None);
            assert_eq!(shown["lesson"][first.id()], true);
            assert_eq!(shown["lesson"][second.id()], false);
            assert_eq!(shown["lesson"]["action_ids"], json!([second.id()]));
            assert_eq!(one.treasury.balance(), Amount { gold: 7, metal });
            assert_eq!(second.status(&one).missing, Amount { gold: 11, metal: 2 });
            assert_eq!(one.inventory, trained.inventory);
            assert_eq!(shown["role"], before["role"]);
        }
    }

    #[test]
    fn урок_должен_показать_обе_покупки_в_архиве_без_истории_их_порядка() {
        use guild_systems::treasury::{Amount, Treasury};
        let s = courtyard();
        let mut trained = step(&s, preview(&s, Research::Training));
        for _ in 0..3 {
            trained = trip(&trained, FOUNDER, true);
        }
        trained.treasury =
            Treasury::from_validated(Amount { gold: 36, metal: 5 }, trained.treasury.wins());
        trained.validate().unwrap();
        let id = trained.trails.company.previous[0].end.attempt;
        let mut homes = Vec::new();
        for order in [
            [Research::Watch, Research::Infirmary],
            [Research::Infirmary, Research::Watch],
        ] {
            let paid = order
                .into_iter()
                .fold(trained.clone(), |s, node| step(&s, preview(&s, node)));
            let saved = paid.clone();
            let home = view(&paid, None);
            let receipt = view(&paid, Some(id));
            assert_eq!(
                home["lesson"],
                json!({"training":true,"watch":true,"infirmary":true,"action_ids":[]})
            );
            assert_eq!(
                home["summary"],
                "Теперь здесь хлопают, когда оба снова поднимают мечи."
            );
            assert_eq!(receipt["lesson"], home["lesson"]);
            assert_eq!(receipt["outcome_text"], "Отряд победил.");
            assert_eq!(home["outcome_text"], "");
            assert_eq!(paid, saved);
            homes.push(home);
        }
        assert_eq!(homes[0], homes[1]);
    }

    #[test]
    fn развилка_должна_оставить_другую_сторону_после_повтора_в_любом_порядке() {
        let s = at_gate();
        let start = view(&s, None);
        assert_eq!(start["stage"], "promises");
        assert!(start["next_route_id"].is_null());
        assert_eq!(start["routes"][0]["route_id"], 2);
        assert_eq!(start["routes"][1]["route_id"], 7);
        for (first, second) in [(2, 7), (7, 2)] {
            let one = finish(send(&s, FOUNDER, first), true);
            let shown = view(&one, None);
            assert_eq!(shown["stage"], "eyes");
            assert_eq!(shown["left_done"], first == 2);
            assert_eq!(shown["right_done"], first == 7);
            assert_eq!(shown["next_route_id"], second);
            assert_eq!(
                shown["routes"],
                json!([{"route_id":second,"difficulty":0,
                "title":atlas_data::get(second,0).unwrap().title}])
            );
            let repeat = finish(send(&one, FOUNDER, first), true);
            assert_eq!(view(&repeat, None)["stage"], "eyes");
            let both = finish(send(&repeat, FOUNDER, second), true);
            let end = view(&both, None);
            assert_eq!(end["stage"], "complete");
            assert_eq!(end["routes"], json!([]));
            assert!(end["next_route_id"].is_null());
        }
    }

    #[test]
    fn развилка_должна_отделить_архивный_исход_от_двора_после_двух_назначений() {
        let ally = HeroId::new(2).unwrap();
        let s = step(&at_gate(), Command::Company(Change::Join(ally)));
        let sent = send(&send(&s, FOUNDER, 2), ally, 7);
        let n = sent.active.unwrap().attempt;
        for won in [false, true] {
            let s = finish(finish(sent.clone(), won), true);
            let before = s.clone();
            let home = view(&s, None);
            let archived = view(&s, Some(n));
            assert_eq!(home["left_done"], true);
            assert_eq!(home["right_done"], won);
            assert_eq!(home["outcome_text"], "");
            assert_eq!(archived["founder_present"], false);
            assert_eq!(
                archived["outcome_text"],
                if won {
                    "Отряд победил."
                } else {
                    "Отряд отступил."
                }
            );
            for key in ["stage", "text", "routes", "next_route_id"] {
                assert_eq!(home[key], archived[key]);
            }
            assert_eq!(s, before);
        }
    }

    #[test]
    fn первая_черта_должна_назвать_основателя_и_только_доступный_путь() {
        let s = new();
        let v = view(&s, None);
        assert_eq!(v["stage"], "vaults");
        assert_eq!(v["next_route_id"], 0);
        assert_eq!(v["role"]["title"], "Мечник");
        assert_eq!(v["role"]["guild_role"], "Основатель");
        assert!(v["founder_present"].is_null());
        let text = v["text"].as_str().unwrap();
        assert!(text.contains(&s.founder));
        assert!(text.contains(atlas_data::get(0, 0).unwrap().title));
        assert!(!text.contains(atlas_data::get(1, 0).unwrap().title));
    }

    #[test]
    fn первая_черта_должна_оставить_цель_после_отступления() {
        let s = trip(&new(), FOUNDER, false);
        let v = view(&s, Some(s.last.unwrap().attempt));
        assert_eq!(v["founder_present"], true);
        assert_eq!(v["next_route_id"], 0);
        assert!(v["text"].as_str().unwrap().contains("отступил"));
    }

    #[test]
    fn первая_черта_должна_помнить_отступление_после_победы_соседей() {
        let ally = HeroId::new(2).unwrap();
        let s = step(&new(), Command::Company(Change::Join(ally)));
        let lost = trip(&s, FOUNDER, false);
        let prior = lost.last.unwrap().attempt;
        let s = trip(&lost, ally, true);
        let saved = s.clone();
        let v = view(&s, Some(s.last.unwrap().attempt));
        assert_eq!(v["founder_present"], false);
        let home = view(&s, None);
        assert!(home["text"].as_str().unwrap().contains("белая стрелка"));
        assert!(home["founder_present"].is_null());
        assert_eq!(v["next_route_id"], 1);
        assert!(v["text"].as_str().unwrap().contains("следующий отряд"));
        assert!(!v["text"].as_str().unwrap().contains(&s.founder));
        let old = view(&s, Some(prior));
        assert_eq!(old["founder_present"], true);
        assert_eq!(old["next_route_id"], 1);
        assert!(old["text"].as_str().unwrap().contains("отступил"));
        assert!(view(&s, Some(999))["founder_present"].is_null());
        assert_eq!(saved, s);
    }

    #[test]
    fn первая_черта_не_должна_приписывать_старую_победу_основателю() {
        let mut s = new();
        s.trails.history =
            guild_systems::grants::History::legacy([1, 0, 0], 0, 0, None, false, 1).unwrap();
        let v = view(&s, None);
        assert!(v["founder_present"].is_null());
        assert_eq!(v["stage"], "pass");
        assert!(
            v["text"]
                .as_str()
                .unwrap()
                .starts_with("На воротах отмечен")
        );
        s.trails.history =
            guild_systems::grants::History::legacy([2, 1, 0], 0, 0, None, false, 3).unwrap();
        let v = view(&s, None);
        assert_eq!(v["stage"], "promises");
        assert_eq!(v["routes"].as_array().unwrap().len(), 2);
        assert_eq!(v["left_done"], false);
        assert_eq!(v["right_done"], false);
        assert!(v["next_route_id"].is_null());
    }
}
