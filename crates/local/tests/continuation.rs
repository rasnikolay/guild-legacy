use guild_core::{
    Campaign, CampaignCommand, Encounter, Playback,
    battle::{Attack, BattleEvent, Enemy, WINDUP_TICKS},
    progression::{Founder, Weapon, WeaponId},
};
use guild_local::{LocalSlot, export_save, preview_import};
use guild_profiles::{SlotId, Snapshot, StoreError, advance, insert, load};
use std::{fs, num::NonZeroU128};
use tempfile::tempdir;

fn weapon(id: u64, damage: u32) -> Weapon {
    Weapon {
        id: WeaponId(id.try_into().unwrap()),
        damage: damage.try_into().unwrap(),
    }
}

fn first_hit(campaign: &Campaign) -> u32 {
    let target = Enemy {
        id: 7,
        hp: 20,
        damage: 1,
    };
    let battle = campaign.start_battle(10, vec![target]).unwrap();
    let mut run = Encounter::new(battle, 17);
    for _ in 0..=WINDUP_TICKS {
        for event in run.pulse(Playback::Quad).into_iter().flatten() {
            if let BattleEvent::Contact {
                attack: Attack::Basic(7),
                damage,
                ..
            } = event
            {
                return damage;
            }
        }
    }
    panic!("expected a basic attack on target 7");
}

#[tokio::test(flavor = "current_thread")]
async fn после_переноса_герой_должен_бить_выбранным_клинком_и_сохранить_прогресс() {
    let root = tempdir().unwrap();
    let mut source = LocalSlot::new(root.path(), SlotId(NonZeroU128::MIN));
    let mut destination = LocalSlot::new(root.path(), SlotId(2_u128.try_into().unwrap()));
    let file = root.path().join("продолжение.glsave");

    let original = weapon(1, 3);
    let alternative = weapon(2, 8);
    let mut founder = Founder::new(original);
    founder.receive_weapon(alternative).unwrap();
    founder.gain_experience(135);
    let campaign = Campaign::with_founder(NonZeroU128::MIN, "a", "Маяк", founder).unwrap();
    assert_eq!(first_hit(&campaign), 3);
    let start = insert(&mut source, Snapshot::first(campaign))
        .await
        .unwrap();
    let equipped = advance(
        &mut source,
        &start,
        CampaignCommand::EquipWeapon(alternative.id),
    )
    .await
    .unwrap();

    export_save(&equipped, &file).await.unwrap();
    let preview = preview_import(&file).await.unwrap();
    preview.import_into(&mut destination).await.unwrap();
    let saved = load(&mut destination).await.unwrap().unwrap();
    let restored = saved.snapshot().campaign();
    assert_eq!(first_hit(restored), 8);
    assert_eq!(restored.founder().storage(), &[original]);
    assert_eq!(restored.founder().total_experience(), 135);
    assert_eq!(saved.snapshot(), equipped.snapshot());
}

#[tokio::test(flavor = "current_thread")]
async fn переход_с_v1_должен_оставить_оригинал_для_старой_сборки() {
    let root = tempdir().unwrap();
    let id = SlotId(NonZeroU128::MIN);
    let mut source = LocalSlot::new(root.path(), id);
    let mut destination = LocalSlot::new(root.path(), SlotId(2_u128.try_into().unwrap()));
    let directory = root.path().join(id.to_string());
    let original = include_bytes!("../../profiles/tests/fixtures/v1.json");
    fs::create_dir(&directory).unwrap();
    let path = directory.join("current.glsave");
    fs::write(&path, original).unwrap();

    let old = load(&mut source).await.unwrap().unwrap();
    assert!(old.requires_copy());
    let rename = CampaignCommand::RenameGuild("Копия".into());
    assert!(matches!(
        advance(&mut source, &old, rename.clone()).await,
        Err(StoreError::CopyRequired)
    ));
    let copy = insert(&mut destination, old.snapshot().clone())
        .await
        .unwrap();
    let next = advance(&mut destination, &copy, rename).await.unwrap();
    assert_eq!(next.snapshot().revision(), 3);
    assert_eq!(fs::read(path).unwrap(), original);
}
