use guild_local::{LocalSlot, list_slots};
use guild_profiles::{SlotId, contract::sample, insert, load};
use std::{fs, num::NonZeroU128};

#[tokio::test(flavor = "current_thread")]
async fn повреждённая_кампания_не_должна_скрывать_другие_прохождения_того_же_сюжета() {
    let root = tempfile::tempdir().unwrap();
    let mut ids = Vec::new();
    for n in 1..=2 {
        let id = SlotId(NonZeroU128::new(n).unwrap());
        ids.push(id);
        insert(&mut LocalSlot::new(root.path(), id), sample(n, "story_a"))
            .await
            .unwrap();
    }
    fs::write(
        root.path().join(ids[0].to_string()).join("current.glsave"),
        b"incomplete",
    )
    .unwrap();
    fs::create_dir(root.path().join("unrelated")).unwrap();
    assert_eq!(list_slots(root.path()).await.unwrap(), ids);
    let valid = load(&mut LocalSlot::new(root.path(), ids[1]))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(valid.snapshot().campaign().id().get(), 2);
}
