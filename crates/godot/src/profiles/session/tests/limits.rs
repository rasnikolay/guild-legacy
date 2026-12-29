use super::*;

async fn limit(root: &PathBuf, extra: bool) -> Session {
    let source = Snapshot::decode(include_bytes!("revision.json")).unwrap();
    assert_eq!(source.revision(), i64::MAX as u64 - 4);
    let mut slot = LocalSlot::new(root, SlotId(NonZeroU128::MIN));
    let before = insert(&mut slot, source).await.unwrap();
    if extra {
        advance(
            &mut slot,
            &before,
            CampaignCommand::RenameGuild("Test2".into()),
        )
        .await
        .unwrap();
    }
    let mut session = Session::default();
    session.execute(Command::Init(root.clone())).await.unwrap();
    session
}

async fn win(s: &mut Session) {
    let ticket = s.ticket().unwrap();
    s.execute(Command::Finish {
        ticket,
        outcome: BattleOutcome::Victory,
        steps: 20,
    })
    .await
    .unwrap();
}

#[test]
fn старт_должен_отказаться_до_первой_записи_если_осталось_три() {
    with_catalog(async |root| {
        let mut s = limit(&root, true).await;
        let (id, base) = s.current.clone().unwrap();
        assert!(s.execute(Command::Begin).await.is_err());
        let target = root.join("out.glsave");
        s.execute(Command::Export(id.to_string(), target.clone()))
            .await
            .unwrap();
        assert_eq!(
            Snapshot::decode(&fs::read(target).unwrap()).unwrap(),
            *base.snapshot()
        );
        assert_eq!(
            s.read(&id.to_string()).await.unwrap().1.snapshot(),
            base.snapshot()
        );
    });
}

#[test]
fn четыре_ревизии_должны_сохранить_итог_после_перезапуска() {
    with_catalog(async |root| {
        let mut s = limit(&root, false).await;
        s.execute(Command::Begin).await.unwrap();
        win(&mut s).await;
        let before = s.ticket().unwrap();
        assert!(
            s.execute(Command::Equip(format!("{}:2", s.generation)))
                .await
                .is_err()
        );
        assert!(s.ticket() == Some(before));
        win(&mut s).await;
        let mut reopened = Session::default();
        reopened.execute(Command::Init(root)).await.unwrap();
        reopened.execute(Command::Begin).await.unwrap();
        win(&mut reopened).await;
        let end = reopened.current.unwrap().1;
        assert_eq!(end.snapshot().revision(), i64::MAX as u64);
        assert!(
            end.snapshot()
                .campaign()
                .expedition()
                .last()
                .unwrap()
                .reward
                .is_some()
        );
    });
}

#[test]
fn возврат_должен_отклонить_уже_исчерпанный_резерв() {
    with_catalog(async |root| {
        let s = limit(&root, true).await;
        let (id, loaded) = s.current.unwrap();
        advance(
            &mut LocalSlot::new(&root, id),
            &loaded,
            CampaignCommand::BeginExpedition,
        )
        .await
        .unwrap();
        let mut reopened = Session::default();
        reopened.execute(Command::Init(root.clone())).await.unwrap();
        assert!(reopened.execute(Command::Begin).await.is_err());
        reopened
            .execute(Command::Export(id.to_string(), root.join("out.glsave")))
            .await
            .unwrap();
    });
}

#[test]
fn при_переполнении_опыта_старт_не_должен_изменить_слот() {
    with_catalog(async |root| {
        let founder = Founder::restore(weapon(1, 3), vec![], u32::MAX - 1).unwrap();
        let data = Snapshot::first(
            Campaign::with_founder(NonZeroU128::MIN, "r01", "Test", founder).unwrap(),
        );
        let mut slot = LocalSlot::new(&root, SlotId(NonZeroU128::MIN));
        insert(&mut slot, data.clone()).await.unwrap();
        let mut s = Session::default();
        s.execute(Command::Init(root)).await.unwrap();
        assert!(s.execute(Command::Begin).await.is_err());
        assert_eq!(load(&mut slot).await.unwrap().unwrap().snapshot(), &data);
    });
}

#[test]
fn разницы_должны_сохранить_значения_и_порядок_склада() {
    with_catalog(async |root| {
        let stock = (2..=42).rev().map(|n| weapon(n, n as u32)).collect();
        let founder = Founder::restore(weapon(1, 17), stock, 0).unwrap();
        let expected = founder
            .storage()
            .iter()
            .map(|w| (*w, founder.damage_delta(w.id).unwrap()))
            .collect::<Vec<_>>();
        let data = Snapshot::first(
            Campaign::with_founder(NonZeroU128::MIN, "r01", "Test", founder).unwrap(),
        );
        let mut slot = LocalSlot::new(&root, SlotId(NonZeroU128::MIN));
        insert(&mut slot, data).await.unwrap();
        let view = Session::default()
            .execute(Command::Init(root))
            .await
            .unwrap();
        assert_eq!(view.storage, expected);
    });
}

#[test]
fn возобновление_должно_оставлять_место_на_реальные_шаги() {
    with_catalog(async |root| {
        let point = Checkpoint {
            attempt: 1,
            encounter: ENCOUNTERS,
            completed_steps: u64::MAX - 1,
        };
        let founder = Founder::new(weapon(1, 3));
        let expedition = Expedition::restore(0, Some(point), None, &founder).unwrap();
        let data = Snapshot::first(
            Campaign::restore(NonZeroU128::MIN, "r01", "Test", "A", founder, expedition).unwrap(),
        );
        let id = SlotId(NonZeroU128::MIN);
        insert(&mut LocalSlot::new(&root, id), data.clone())
            .await
            .unwrap();
        let mut game = Session::default();
        game.execute(Command::Init(root.clone())).await.unwrap();
        assert!(game.execute(Command::Begin).await.is_err());
        let target = root.join("out.glsave");
        game.execute(Command::Export(id.to_string(), target.clone()))
            .await
            .unwrap();
        assert_eq!(Snapshot::decode(&fs::read(target).unwrap()).unwrap(), data);
    });
}
