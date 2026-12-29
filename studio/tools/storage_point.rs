// Только в изолированной тестовой копии исправленного 3c158a2.
// Вставить внутрь #[cfg(test)] mod capacity в session/runs.rs рядом с point().
// Не включать в экспорт. I запускает только этот тест после проверки изоляции.
#[test]
#[ignore = "Только отдельный пустой корень storage_entry в песочнице"]
fn storage_point() {
    use guild_profiles::MAX_BYTES;
    use guild_systems::{
        ids::ItemId,
        inventory::{Item, ItemDef, ItemSpec, IssuedItem, Quality, Source},
        treasury::Amount,
    };
    use std::{env, fs, io::Write, path::{Path, PathBuf}};

    fn destination() -> PathBuf {
        let home = PathBuf::from(env::var_os("HOME").unwrap());
        assert!(env::var_os("CFFIXED_USER_HOME").as_deref() == Some(home.as_os_str()));
        let case = home.parent().unwrap().file_name().unwrap().to_str().unwrap();
        let suffix = case.strip_prefix("storage_entry-").unwrap();
        assert!(!suffix.is_empty() && suffix.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-'));
        let expected = Path::new("/private/tmp/gl-20261228-080050").join(case).join("sandbox");
        assert!(home.as_os_str() == expected.as_os_str());
        let root = home.join("gl-studio-storage_entry");
        let target = root.join("studio-current.bin");
        assert!(env::var_os("GL_STORAGE_FILE").as_deref() == Some(target.as_os_str()));
        for path in [&home, &root] {
            assert!(fs::symlink_metadata(path).unwrap().is_dir());
        }
        let mut entries = fs::read_dir(&root).unwrap();
        let only = entries.next().unwrap().unwrap();
        assert!(only.file_name() == ".gl-test" && entries.next().is_none());
        let marker = fs::symlink_metadata(only.path()).unwrap();
        assert!(marker.is_file() && marker.len() == 0);
        target
    }

    // "Boots" на байт короче "Gloves". В порядке выдачи у перчаток
    // 38 цифр ID, у сапог 39, поэтому длина записи не меняется.
    fn fill(base: &State, count: usize) -> State {
        let mut stock = base.inventory.storage().to_vec();
        for n in 0..count {
            let issued = IssuedItem {
                id: ItemId::new(10_u128.pow(38) - RELEASE as u128 + n as u128).unwrap(),
                spec: ItemSpec {
                    def: if n < RELEASE { ItemDef::Gloves } else { ItemDef::Boots },
                    base: 3,
                    quality: Quality::Gray,
                    property: None,
                },
                source: Source::Route,
            };
            stock.push(Item::restore(issued, 0, false).unwrap());
        }
        let mut draft = base.clone();
        draft.inventory = Inventory::restore(
            stock.last().unwrap().id(),
            base.inventory.heroes().map(|(h, gear)| (h, gear.clone())),
            stock,
        ).unwrap();
        draft
    }

    const RELEASE: usize = 128;
    let path = destination();
    let base = point();
    assert_eq!(base.run_ids(), [2]);
    assert_eq!(base.assignment(2), 2);
    assert_eq!(base.active.unwrap().encounter, 3);
    assert_eq!(base.run().unwrap().tick, 196);
    assert_eq!(base.treasury.balance(), Amount { gold: 5, metal: 2 });
    // У первых сапог увеличивается ещё и общий счётчик ID.
    let first_boots = encode(&fill(&base, RELEASE + 1)).unwrap().len();
    let width = encode(&fill(&base, RELEASE + 2)).unwrap().len() - first_boots;
    let count = RELEASE + 1 + (MAX_BYTES - first_boots - 128) / width;
    let bytes = encode(&fill(&base, count)).unwrap();
    assert_eq!(bytes.len(), first_boots + (count - RELEASE - 1) * width);
    let saved = decode(&bytes).unwrap();
    assert!(encode(&saved).unwrap() == bytes);
    assert!(Live::restore(&saved).unwrap().storage_hold);
    assert!(storage::resume(&saved, &saved).is_err());

    // Проверяем отказ и разгрузку только на черновиках. На диск идёт
    // исходная точка перед последним контактом, без подстановки итога.
    let mut live = Live::recover(&saved).unwrap();
    assert_eq!(live.pulse(&saved, 1).unwrap()["settle"], true);
    let end = live.settle(&saved).unwrap();
    assert_eq!(end.treasury.balance().gold, 10);
    assert_eq!(encode(&end).unwrap_err(), crate::wire::TOO_LARGE);
    let ids = saved.inventory.storage().iter().filter(|item| item.issued().spec.def == ItemDef::Gloves)
        .map(Item::id).collect::<Vec<_>>();
    assert_eq!(ids.len(), RELEASE);
    let review = Review::new(&saved, &ids).unwrap();
    assert_eq!(review.metal(), RELEASE as u64);
    let mut freed = saved.apply(saved.revision, Command::Salvage(Box::new(review))).unwrap().unwrap();
    freed.trails.company.storage_hold = true;
    assert_eq!(freed.treasury.balance(), Amount { gold: 5, metal: 130 });
    let held = encode(&freed).unwrap();
    let free = MAX_BYTES - held.len();
    let reserve = crate::store::outcome_reserve(&freed);
    assert!(free >= reserve);
    let reopened = decode(&held).unwrap();
    assert!(reopened == freed);
    assert!(reopened.inventory.storage().iter().all(|i| i.issued().spec.def != ItemDef::Gloves));
    assert_eq!(reopened.inventory.storage().iter().filter(|i| i.issued().spec.def == ItemDef::Boots).count(), count - RELEASE);
    assert!(Live::restore(&reopened).unwrap().storage_hold);
    assert!(storage::resume(&freed, &reopened).unwrap().is_some());

    assert!(destination() == path);
    let mut file = fs::OpenOptions::new().write(true).create_new(true).open(path).unwrap();
    file.write_all(&bytes).unwrap();
    file.sync_all().unwrap();
    println!("GL_STORAGE_POINT_OK gloves={RELEASE} bytes={} free_after={free} reserve={reserve} boots={}", bytes.len(), count - RELEASE);
}
