#[cfg(not(feature = "prototypes"))]
fn main() -> std::process::ExitCode {
    eprintln!("Для контрольного переноса добавьте --features prototypes.");
    std::process::ExitCode::FAILURE
}

#[cfg(feature = "prototypes")]
fn main() -> std::process::ExitCode {
    match trip::run() {
        Ok(marker) => {
            println!("{marker}");
            std::process::ExitCode::SUCCESS
        }
        Err(reason) => {
            eprintln!("{reason}");
            std::process::ExitCode::FAILURE
        }
    }
}

#[cfg(feature = "prototypes")]
mod trip {
    use guild_studio::{
        book, transfer,
        wire::{self, squad::Campaign},
    };
    use guild_systems::{
        campaign::{Command, ENCOUNTERS, FOUNDER, State},
        forge::{self, Action},
        formation::{Actor, Position, Selection, Slots},
        growth::{PersonalChoice, PersonalProgress},
        ids::{HeroId, ItemId},
        inventory::{Inventory, Location, Slot},
        party_encounter::{Encounter, Enemy},
        party_state::PartyState,
        roster::JoinFact,
        stats::Target,
    };
    use std::{
        env,
        ffi::OsStr,
        fs::File,
        io::Read,
        num::NonZeroU128,
        path::{self, Path, PathBuf},
    };

    type Check<T> = Result<T, &'static str>;
    const SAMPLE: &str = "Не удалось подготовить контрольный образец.";
    const READ: &str =
        "Не удалось открыть тестовую копию. Проверьте путь, формат и целостность файла.";
    const WRONG: &str = "Копия отличается от контрольного образца. Проверьте этап и версии пакета.";
    const WRITE: &str =
        "Запись не подтверждена. Проверьте права и свободное место, выберите новое имя.";
    const TARGET: &str = "Не удалось подтвердить смену первой цели при перестановке.";
    const GEAR: &str = "Не удалось подтвердить передачу вещи единственному владельцу.";

    fn apply(state: &mut State, command: Command) -> Check<()> {
        *state = state
            .apply(state.revision, command)
            .map_err(|_| SAMPLE)?
            .ok_or(SAMPLE)?;
        Ok(())
    }

    fn reward(state: &State) -> Check<ItemId> {
        let item = state
            .last
            .and_then(|outcome| outcome.reward)
            .ok_or(SAMPLE)?;
        if item.spec.def.slot() != Slot::Boots
            || state.inventory.location(item.id) != Some(Location::Storage)
        {
            return Err(GEAR);
        }
        Ok(item.id)
    }

    fn sample() -> Check<State> {
        let mut state = State::new(NonZeroU128::MAX, "party-trip", "Гильдия", "Участник 1")
            .map_err(|_| SAMPLE)?;
        state.inventory =
            Inventory::migrate(FOUNDER, (7, 5), [(u64::MAX, 2)]).map_err(|_| SAMPLE)?;
        state.revision = i64::MAX as u64;
        state.progress = PersonalProgress::restore(i64::MAX as u64, None).map_err(|_| SAMPLE)?;
        let mut log = book::restore(&state, None);
        for _ in 0..5 {
            apply(&mut state, Command::Begin)?;
            for _ in 0..ENCOUNTERS {
                let point = state.active.ok_or(SAMPLE)?;
                apply(
                    &mut state,
                    Command::Finish {
                        point,
                        won: true,
                        steps: 240,
                    },
                )?;
                book::observe(&state, &mut log);
            }
        }
        state.journal = Some(log.snapshot());
        apply(&mut state, Command::Choose(PersonalChoice::Health))?;
        let preview = forge::preview(
            &state.inventory,
            &state.treasury,
            state.revision,
            reward(&state)?,
            Action::Sharpen,
        )
        .map_err(|_| SAMPLE)?;
        apply(&mut state, Command::Forge(Box::new(preview)))?;
        Ok(state)
    }

    // После штатной проверки пути и формата сверяем и сами байты, включая пробелы.
    fn exact_bytes(path: &Path, expected: &[u8]) -> Check<()> {
        let mut bytes = Vec::new();
        File::open(path)
            .map_err(|_| READ)?
            .take(expected.len() as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| READ)?;
        if bytes != expected {
            return Err(WRONG);
        }
        Ok(())
    }

    fn original(path: &Path, source: &State) -> Check<Campaign> {
        let copy = transfer::preview_squad(path, 2).map_err(|_| READ)?;
        exact_bytes(path, &wire::encode(source).map_err(|_| SAMPLE)?)?;
        if copy != Campaign::migrate(source, 2).map_err(|_| SAMPLE)? {
            return Err(WRONG);
        }
        Ok(copy)
    }

    fn places(front: HeroId, back: HeroId) -> Slots {
        [None, Some(front), None, None, Some(back)]
    }

    fn arrange(party: &mut PartyState, proposed: Slots) -> Check<()> {
        let snapshot = party.snapshot();
        let selection = Selection {
            actor: Actor::Player,
            expected: snapshot.formation.slots(),
            proposed,
        };
        party
            .select(snapshot.version, selection)
            .map_err(|_| TARGET)?;
        Ok(())
    }

    // Начало боя меняет назначение и ревизию, поэтому оба боя проводим на копиях.
    fn first_target(mut party: PartyState) -> Check<(Position, HeroId)> {
        let battle = party.begin(party.snapshot().version).map_err(|_| TARGET)?;
        let enemy = Enemy {
            target: Target { hp: 100, shield: 0 },
            damage: 1,
        };
        Encounter::new(battle, enemy, 20, 10)
            .map_err(|_| TARGET)?
            .next_target()
            .ok_or(TARGET)
    }

    fn prepare(copy: &mut Campaign, guest: HeroId, boots: ItemId) -> Check<()> {
        let party = &mut copy.party;
        let initial = party.snapshot();
        if initial.roster.heroes().len() != 1
            || initial.formation.slots() != [Some(FOUNDER), None, None, None, None]
            || initial.inventory.location(boots) != Some(Location::Storage)
        {
            return Err(WRONG);
        }
        party
            .join(
                initial.version,
                JoinFact::Confirmed {
                    id: guest,
                    name: "Участник 2".into(),
                },
            )
            .map_err(|_| "Не удалось добавить второго участника.")?;
        let preview = party
            .preview(party.snapshot().version, guest, boots)
            .map_err(|_| GEAR)?;
        party.confirm(preview).map_err(|_| GEAR)?;

        let mut reverse = party.clone();
        arrange(&mut reverse, places(FOUNDER, guest))?;
        arrange(party, places(guest, FOUNDER))?;
        if first_target(reverse)? != (Position::F2, FOUNDER)
            || first_target(party.clone())? != (Position::F2, guest)
        {
            return Err(TARGET);
        }
        Ok(())
    }

    fn verify(copy: &Campaign, source: &State, guest: HeroId, boots: ItemId) -> Check<()> {
        let saved = copy.party.snapshot();
        if saved.inventory.location(boots) != Some(Location::Equipped(guest, Slot::Boots))
            || saved
                .inventory
                .items()
                .filter(|item| item.id() == boots)
                .count()
                != 1
            || saved.inventory.item(boots) != source.inventory.item(boots)
            || saved
                .inventory
                .item(boots)
                .is_none_or(|item| item.level() != 1)
        {
            return Err(GEAR);
        }
        let founder = saved.roster.hero(FOUNDER).map_err(|_| WRONG)?;
        let second = saved.roster.hero(guest).map_err(|_| WRONG)?;
        if founder.progress != source.progress
            || founder.progress.total_experience() <= i64::MAX as u64
            || founder.progress.choice() != Some(PersonalChoice::Health)
            || second.progress != PersonalProgress::default()
        {
            return Err("Не совпадают опыт или личный выбор.");
        }
        if saved.campaign != NonZeroU128::MAX
            || boots.get() <= u128::from(u64::MAX)
            || saved.version.revision <= i64::MAX as u64
            || saved.version.revision != source.revision + 3
            || saved.formation.slots() != places(guest, FOUNDER)
            || copy.treasury() != source.treasury
            || copy.last() != source.last
        {
            return Err(WRONG);
        }
        Ok(())
    }

    fn file(arg: &OsStr, extension: &str) -> Check<PathBuf> {
        let path = Path::new(arg);
        if !path
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case(extension))
        {
            return Err("Проверьте расширения и порядок файлов для этого этапа.");
        }
        path::absolute(path).map_err(|_| "Не удалось определить полный путь к файлу.")
    }

    pub fn run() -> Check<&'static str> {
        let args: Vec<_> = env::args_os().skip(1).collect();
        match args.as_slice() {
            [mode, output] if mode == "outgoing" => {
                let path = file(output, "glstudio")?;
                let source = sample()?;
                transfer::export_new(&path, &source).map_err(|_| WRITE)?;
                original(&path, &source)?;
                Ok("GL_TRIP_OUTGOING_OK")
            }
            [mode, input, output] if mode == "stopover" || mode == "returning" => {
                let studio = file(input, "glstudio")?;
                let party = file(output, "glparty")?;
                let source = sample()?;
                let mut expected = original(&studio, &source)?;
                let guest = HeroId::new(2).ok_or(SAMPLE)?;
                let boots = reward(&source)?;
                prepare(&mut expected, guest, boots)?;
                verify(&expected, &source, guest, boots)?;
                if mode == "stopover" {
                    transfer::export_squad(&party, &expected).map_err(|_| WRITE)?;
                }
                let actual = transfer::preview_squad(&party, 3).map_err(|_| READ)?;
                let bytes = expected.encode().map_err(|_| SAMPLE)?;
                exact_bytes(&party, &bytes)?;
                if actual.encode().map_err(|_| READ)? != bytes {
                    return Err(WRONG);
                }
                verify(&actual, &source, guest, boots)?;
                exact_bytes(&studio, &wire::encode(&source).map_err(|_| SAMPLE)?)?;
                Ok(if mode == "stopover" {
                    "GL_TRIP_STOPOVER_OK"
                } else {
                    "GL_TRIP_RETURNING_OK"
                })
            }
            _ => Err(
                "Нужен этап outgoing с одним файлом либо stopover или returning с двумя файлами.",
            ),
        }
    }
}
