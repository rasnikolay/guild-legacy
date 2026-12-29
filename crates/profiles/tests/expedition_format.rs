use guild_core::{
    Campaign, CampaignCommand,
    battle::BattleOutcome::{self, Defeat, Victory},
    expedition::{ENCOUNTERS, Expedition},
};
use guild_profiles::{Change, Slot, SlotId, Snapshot, StoreError, advance, insert, load};
use std::{
    num::NonZeroU128,
    pin::pin,
    task::{Context, Poll, Waker},
};

const V1: &[u8] = include_bytes!("fixtures/v1.json");
// Frozen independently of the current serializer, including the original v2 checksum.
const V2: &str = include_str!("fixtures/v2.json");

fn campaign() -> Campaign {
    let initial = Campaign::new(NonZeroU128::MAX, "fixture_a", "Янтарь").unwrap();
    Campaign::restore(
        initial.id(),
        initial.story(),
        initial.guild_name(),
        "Лея",
        initial.founder().clone(),
        Expedition::default(),
    )
    .unwrap()
}

fn finish(campaign: &mut Campaign, outcome: BattleOutcome, steps: u64) {
    let point = campaign.expedition().active().unwrap();
    campaign
        .apply(CampaignCommand::FinishEncounter {
            point,
            outcome,
            steps,
        })
        .unwrap();
}

#[test]
fn снимок_должен_сохранить_итог_и_имущество_при_продолжении_новой_вылазки() {
    let mut campaign = campaign();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    for _ in 0..ENCOUNTERS {
        finish(&mut campaign, Victory, 10);
    }
    let reward = campaign.expedition().last().unwrap().reward.unwrap();
    campaign
        .apply(CampaignCommand::EquipWeapon(reward.weapon.id))
        .unwrap();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    finish(&mut campaign, Victory, 17);

    let original = Snapshot::first(campaign);
    let bytes = original.encode();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(json["format"], 3);
    assert_eq!(Snapshot::decode(&bytes).unwrap(), original);
}

#[test]
fn снимок_должен_сохранить_полное_число_шагов_при_поражении() {
    let mut campaign = campaign();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    finish(&mut campaign, Defeat, u64::MAX);
    let original = Snapshot::first(campaign);
    assert_eq!(Snapshot::decode(&original.encode()).unwrap(), original);
}

#[test]
fn чтение_v1_должно_добавить_основателя_без_вылазок() {
    let source = Snapshot::decode(V1).unwrap();
    assert_eq!(source.campaign().founder_name(), "Рен");
    assert_eq!(source.campaign().expedition(), &Expedition::default());
}

#[test]
fn чтение_v2_должно_сохранить_прежний_прогресс_основателя() {
    let source = Snapshot::decode(V2.as_bytes()).unwrap();
    let campaign = source.campaign();
    assert_eq!(campaign.founder_name(), "Рен");
    assert_eq!(campaign.expedition(), &Expedition::default());
    let founder = campaign.founder();
    assert_eq!(founder.total_experience(), 135);
    assert_eq!(founder.equipped().id.0.get(), u64::MAX);
    assert_eq!(founder.attack_damage(), 9);
    let items: Vec<_> = founder
        .storage()
        .iter()
        .map(|item| (item.id.0.get(), item.damage.get()))
        .collect();
    assert_eq!(
        items,
        [
            (1, 3),
            (2, 4),
            (3, 5),
            (4, 6),
            (5, 7),
            (6, 8),
            (7, 9),
            (8, 10)
        ]
    );
}

#[test]
fn переход_на_v3_не_должен_увеличивать_снимок_с_заполненным_складом() {
    // At eight items the saving already covers the new fields. Every
    // additional item frees the same number of bytes regardless of its ID.
    let original: serde_json::Value = serde_json::from_str(V2).unwrap();
    let compact = serde_json::to_vec(&original).unwrap();
    let copy = Snapshot::decode(&compact).unwrap().encode();
    assert!(copy.len() <= compact.len());
}

struct MemorySlot {
    id: SlotId,
    bytes: Option<Vec<u8>>,
}

impl Slot for MemorySlot {
    fn id(&self) -> SlotId {
        self.id
    }

    async fn read_payload(&mut self) -> Result<Option<Vec<u8>>, StoreError> {
        Ok(self.bytes.clone())
    }

    async fn apply(&mut self, change: Change) -> Result<(), StoreError> {
        if self.bytes.as_deref() != change.expected() {
            return Err(StoreError::Conflict);
        }
        self.bytes = Some(change.payload().to_vec());
        Ok(())
    }
}

// MemorySlot performs no I/O, so a single poll is sufficient.
fn immediate<T>(future: impl Future<Output = T>) -> T {
    let Poll::Ready(value) = pin!(future).poll(&mut Context::from_waker(Waker::noop())) else {
        panic!("unexpected pending operation");
    };
    value
}

#[test]
fn начало_вылазки_не_должно_перезаписывать_слоты_v1_и_v2() {
    for bytes in [V1, V2.as_bytes()] {
        let mut slot = MemorySlot {
            id: SlotId(NonZeroU128::MIN),
            bytes: Some(bytes.to_vec()),
        };
        let old = immediate(load(&mut slot)).unwrap().unwrap();
        assert!(old.requires_copy());
        assert!(matches!(
            immediate(advance(&mut slot, &old, CampaignCommand::BeginExpedition)),
            Err(StoreError::CopyRequired)
        ));
        assert_eq!(slot.bytes.as_deref(), Some(bytes));
    }
}

#[test]
fn копия_v2_должна_продолжить_ревизию_за_границей_i64_без_потери_точности() {
    let source = Snapshot::decode(V2.as_bytes()).unwrap();
    let mut slot = MemorySlot {
        id: SlotId(NonZeroU128::MAX),
        bytes: None,
    };
    let copy = immediate(insert(&mut slot, source)).unwrap();
    let next = immediate(advance(&mut slot, &copy, CampaignCommand::BeginExpedition)).unwrap();
    let restored = immediate(load(&mut slot)).unwrap().unwrap();
    assert!(!restored.requires_copy());
    assert_eq!(restored.snapshot().revision(), 1_u64 << 63);
    assert_eq!(restored.snapshot(), next.snapshot());
}
