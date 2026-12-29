use super::*;
use crate::{arena::scheduler::batch, wire::volley};
use guild_systems::tempo::Playback;

#[test]
fn первый_зал_должен_сохранить_остатки_в_порядке_плана_после_чтения() {
    let ready = approaches::ready();
    let active = send(&ready, 8, 0, false);
    let point = active.active.unwrap();
    let mut arena = room::open(&active).unwrap();
    let run = batch::Run::live(
        active.assignment(point.attempt),
        active.cycle(point.attempt),
        &mut arena,
        600,
        Playback::BACKGROUND,
    )
    .unwrap();
    let row = batch::advance(vec![run], None).unwrap().remove(0);
    let [r] = row.member_reports.as_slice() else {
        panic!("Нужен один итог")
    };
    assert!(!r.won);
    assert_eq!(row.room, 1);
    assert_eq!(arena.view()["targets"][0]["id"], 1);
    let snapshot = volley::snapshot(&active, &arena, row.room)
        .unwrap()
        .unwrap();
    let mut end = step(
        &active,
        Command::TeamReport {
            point,
            won: r.won,
            steps: r.steps,
            reports: vec![(
                r.hero_id,
                Summary {
                    hero_hp: r.hero_hp,
                    damage_taken: r.damage_taken,
                    blocked: r.blocked,
                    brace_blocked: r.brace_blocked,
                    interrupted: r.interrupted,
                    useful: r.useful.counts(),
                },
            )],
            healing: vec![[0; 4]],
            school_uses: vec![r.school_uses],
            threats: row.threats,
        },
    );
    volley::record(&mut end, point.attempt, snapshot).unwrap();
    let saved = copy(&end);
    let receipt = views::archived(&saved, point.attempt).unwrap();
    let battle = &receipt["battle"];
    assert_eq!(battle["opening"]["room"], 1);
    assert_eq!(battle["opening"]["remaining"][0]["id"], 3);
    assert_eq!(battle["opening"]["remaining"][1]["id"], 1);
    assert_eq!(battle["volley_remaining"], battle["opening"]["remaining"]);
    assert_eq!(battle["volley_hits"], json!(arena.volley_hits()));
    assert_eq!(
        battle["volley_remaining"],
        json!(arena.volley_remaining().unwrap())
    );
}
