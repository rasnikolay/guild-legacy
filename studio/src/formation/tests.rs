use super::*;

fn id(value: u64) -> HeroId {
    HeroId::new(value).unwrap()
}

fn roster(available: &[HeroId], limit: usize) -> Roster<'_> {
    Roster { available, limit }
}

fn player(expected: Slots, proposed: Slots) -> Selection {
    Selection {
        actor: Actor::Player,
        expected,
        proposed,
    }
}

fn assert_rejected(
    mut formation: Formation,
    selection: Selection,
    roster: Roster<'_>,
    phase: Phase,
    error: FormationError,
) {
    let before = formation.clone();
    assert_eq!(formation.apply(selection, roster, phase), Err(error));
    assert_eq!(formation, before);
}

#[test]
fn должен_сохранить_одиночный_выбор_после_расширения_списка() {
    let [a, b, c] = [id(17), id(24), id(31)];
    let initial = [Some(a), None, None, None, None];
    let solo = [None, None, None, None, Some(b)];
    let available = [a, b];
    let rules = roster(&available, 2);
    let mut formation = Formation::restore(initial, rules).unwrap();
    formation
        .apply(player(initial, solo), rules, Phase::BetweenAttempts)
        .unwrap();

    let restored = Formation::restore(formation.slots(), roster(&[a, b, c], 3)).unwrap();
    assert_eq!(restored.slots(), solo);
    assert_eq!(restored.hero_at(Position::B3), Some(b));
    assert!(restored.participants().eq([b]));
}

#[test]
fn должен_обменять_места_одной_командой_и_обновить_порядок_портретов() {
    let available @ [a, b] = [id(17), id(24)];
    let rules = roster(&available, 2);
    let before = [None, Some(a), None, Some(b), None];
    let after = [None, Some(b), None, Some(a), None];
    let mut formation = Formation::restore(before, rules).unwrap();

    assert_eq!(
        formation.apply(player(before, after), rules, Phase::BetweenAttempts),
        Ok(Change::Changed)
    );
    assert_eq!(formation.slots(), after);
    assert!(formation.participants().eq([b, a]));
}

#[test]
fn не_должен_запрашивать_запись_при_повторе_текущего_выбора() {
    let available = [id(17)];
    let rules = roster(&available, 2);
    let slots = [None, None, Some(id(17)), None, None];
    let mut formation = Formation::restore(slots, rules).unwrap();
    assert_eq!(
        formation.apply(player(slots, slots), rules, Phase::BetweenAttempts),
        Ok(Change::Unchanged)
    );
}

#[test]
fn не_должен_принимать_пустой_строй() {
    assert_eq!(
        Formation::restore([None; 5], roster(&[id(17)], 2)),
        Err(FormationError::InvalidSize)
    );
}

#[test]
fn не_должен_принимать_лимит_вне_размеров_поля() {
    let slots = [Some(id(17)), None, None, None, None];
    for limit in [0, 6] {
        assert_eq!(
            Formation::restore(slots, roster(&[id(17)], limit)),
            Err(FormationError::InvalidLimit)
        );
    }
}

#[test]
fn не_должен_превышать_лимит_даже_при_наличии_свободных_мест() {
    let available @ [a, b, c] = [id(17), id(24), id(31)];
    let slots = [Some(a), Some(b), None, None, Some(c)];
    assert_eq!(
        Formation::restore(slots, roster(&available, 2)),
        Err(FormationError::InvalidSize)
    );
}

#[test]
fn должен_поддерживать_троих_при_увеличении_лимита() {
    let available @ [a, b, c] = [id(17), id(24), id(31)];
    let slots = [Some(c), None, Some(b), None, Some(a)];
    let formation = Formation::restore(slots, roster(&available, 3)).unwrap();
    assert!(formation.participants().eq([c, b, a]));
}

#[test]
fn не_должен_восстанавливать_героя_сразу_в_двух_местах() {
    let a = id(17);
    let slots = [Some(a), None, None, None, Some(a)];
    assert_eq!(
        Formation::restore(slots, roster(&[a], 2)),
        Err(FormationError::Duplicate(a))
    );
}

#[test]
fn не_должен_перемещать_первого_если_второй_недоступен() {
    let available @ [a, b] = [id(17), id(24)];
    let rules = roster(&available, 2);
    let before = [Some(a), Some(b), None, None, None];
    let after = [Some(b), None, None, None, Some(id(99))];
    assert_rejected(
        Formation::restore(before, rules).unwrap(),
        player(before, after),
        rules,
        Phase::BetweenAttempts,
        FormationError::Unavailable(id(99)),
    );
}

#[test]
fn не_должен_менять_строй_при_возврате_домой_с_открытой_попыткой() {
    let available @ [a, b] = [id(17), id(24)];
    let rules = roster(&available, 2);
    let before = [Some(a), None, None, None, None];
    let after = [None, None, Some(b), None, None];
    assert_rejected(
        Formation::restore(before, rules).unwrap(),
        player(before, after),
        rules,
        Phase::ActiveAttempt,
        FormationError::ActiveAttempt,
    );
}

#[test]
fn не_должен_менять_строй_в_ожидании_записи() {
    let available = [id(17)];
    let rules = roster(&available, 1);
    let before = [Some(id(17)), None, None, None, None];
    let after = [None, Some(id(17)), None, None, None];
    assert_rejected(
        Formation::restore(before, rules).unwrap(),
        player(before, after),
        rules,
        Phase::Busy,
        FormationError::Busy,
    );
}

#[test]
fn не_должен_принимать_правки_от_автоматики() {
    let available @ [a, b] = [id(17), id(24)];
    let rules = roster(&available, 2);
    let before = [Some(a), None, None, None, None];
    let after = [Some(a), None, Some(b), None, None];
    let selection = Selection {
        actor: Actor::Automatic,
        ..player(before, after)
    };
    assert_rejected(
        Formation::restore(before, rules).unwrap(),
        selection,
        rules,
        Phase::BetweenAttempts,
        FormationError::PlayerOnly,
    );
}

#[test]
fn не_должен_затирать_изменившиеся_позиции_устаревшей_командой() {
    let available @ [a, b] = [id(17), id(24)];
    let rules = roster(&available, 2);
    let expected = [Some(a), None, None, None, None];
    let current = [None, Some(a), None, None, None];
    let proposed = [Some(a), None, Some(b), None, None];
    assert_rejected(
        Formation::restore(current, rules).unwrap(),
        player(expected, proposed),
        rules,
        Phase::BetweenAttempts,
        FormationError::StaleSelection,
    );
}

#[test]
fn должен_выбирать_первого_живого_по_рядам_слева_направо() {
    let heroes = [id(5), id(4), id(3), id(2), id(1)];
    let formation = Formation::restore(heroes.map(Some), roster(&heroes, 5)).unwrap();
    let positions = [
        Position::F1,
        Position::F2,
        Position::B1,
        Position::B2,
        Position::B3,
    ];
    for (index, position) in positions.into_iter().enumerate() {
        let alive = &heroes[index..];
        assert_eq!(
            formation.first_target(|hero| alive.contains(&hero)),
            Some((position, heroes[index]))
        );
    }
}

#[test]
fn должен_пропускать_пустые_места_и_выбывшего_без_изменения_строя() {
    let [a, b] = [id(17), id(24)];
    let slots = [None, Some(a), None, None, Some(b)];
    let formation = Formation::restore(slots, roster(&[a, b], 2)).unwrap();
    assert_eq!(
        formation.first_target(|hero| hero == b),
        Some((Position::B3, b))
    );
    assert_eq!(formation.slots(), slots);
}

#[test]
fn не_должен_выбирать_цель_среди_оставшихся_дома() {
    let [a, b] = [id(17), id(24)];
    let slots = [None, None, Some(a), None, None];
    let formation = Formation::restore(slots, roster(&[a, b], 2)).unwrap();
    assert_eq!(formation.first_target(|hero| hero == b), None);
}
