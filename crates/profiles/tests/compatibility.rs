use guild_profiles::Snapshot;

#[test]
fn чтение_v1_должно_сохранять_идентичность_старой_кампании() {
    let source = include_bytes!("fixtures/v1.json");
    let stored = Snapshot::decode(source).unwrap();
    assert_eq!(stored.campaign().id().get(), 42);
    assert_eq!(stored.campaign().story(), "fixture_a");
    assert_eq!(stored.campaign().guild_name(), "Янтарь");
    assert_eq!(stored.revision(), 2);
}
