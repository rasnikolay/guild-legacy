use super::*;

#[test]
fn экспорт_неактивной_копии_должен_отказаться_при_замене_склада() {
    with_catalog(async |root| {
        let first = SlotId(NonZeroU128::MIN);
        let id = SlotId(2.try_into().unwrap());
        let data = starter();
        for n in [first, id] {
            insert(&mut LocalSlot::new(&root, n), data.clone())
                .await
                .unwrap();
        }
        let mut session = Session::default();
        session.execute(Command::Init(root.clone())).await.unwrap();
        session
            .execute(Command::Open(first.to_string()))
            .await
            .unwrap();
        let mut other = data.campaign().clone();
        other
            .apply(CampaignCommand::EquipWeapon(weapon(2, 5).id))
            .unwrap();
        let changed = Snapshot::first(other);
        fs::write(
            root.join(id.to_string()).join("current.glsave"),
            changed.encode(),
        )
        .unwrap();
        let target = root.join("export.glsave");
        let export = || Command::Export(id.to_string(), target.clone());
        assert!(session.execute(export()).await.is_err());
        assert!(!target.exists());
        session.execute(Command::List).await.unwrap();
        session.execute(export()).await.unwrap();
        assert_eq!(
            Snapshot::decode(&fs::read(target).unwrap()).unwrap(),
            changed
        );
    });
}

#[test]
fn возобновление_должно_проверить_исходные_байты_до_встречи() {
    with_catalog(async |root| {
        let mut session = Session::default();
        let id = session
            .execute(Command::Init(root.clone()))
            .await
            .unwrap()
            .current_id;
        session.execute(Command::Begin).await.unwrap();
        let path = root.join(&id).join("current.glsave");
        let mut raw = fs::read(&path).unwrap();
        raw.push(b'\n');
        fs::write(&path, &raw).unwrap();
        assert!(session.execute(Command::Begin).await.is_err());
        assert_eq!(fs::read(&path).unwrap(), raw);
        session.execute(Command::Open(id)).await.unwrap();
        assert!(
            session
                .execute(Command::Begin)
                .await
                .unwrap()
                .prepared
                .is_some()
        );
    });
}
