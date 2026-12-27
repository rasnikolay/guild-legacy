use guild_core::{
    Campaign, CampaignCommand, InvalidCampaign,
    battle::BattleOutcome,
    expedition::{Checkpoint, ENCOUNTERS, ExpeditionError},
};
use guild_local::LocalSlot;
use guild_profiles::{Change, Loaded, Slot, SlotId, Snapshot, StoreError, advance, insert, load};
use std::{num::NonZeroU128, path::Path};
use tempfile::tempdir;

enum Interrupt {
    BeforeWrite,
    AfterWrite,
}

struct InterruptedSlot {
    inner: LocalSlot,
    interrupt: Option<Interrupt>,
}

impl Slot for InterruptedSlot {
    fn id(&self) -> SlotId {
        self.inner.id()
    }

    async fn read_payload(&mut self) -> Result<Option<Vec<u8>>, StoreError> {
        self.inner.read_payload().await
    }

    async fn apply(&mut self, change: Change) -> Result<(), StoreError> {
        match self.interrupt.take() {
            None => return self.inner.apply(change).await,
            Some(Interrupt::BeforeWrite) => {}
            Some(Interrupt::AfterWrite) => self.inner.apply(change).await?,
        }
        Err(StoreError::Unconfirmed("test interruption".into()))
    }
}

fn checkpoint(saved: &Loaded) -> Checkpoint {
    saved.snapshot().campaign().expedition().active().unwrap()
}

fn victory(saved: &Loaded, steps: u64) -> CampaignCommand {
    CampaignCommand::FinishEncounter {
        point: checkpoint(saved),
        outcome: BattleOutcome::Victory,
        steps,
    }
}

async fn interrupt_final_victory(
    root: &Path,
    interrupt: Interrupt,
) -> (InterruptedSlot, Loaded, CampaignCommand) {
    let mut inner = LocalSlot::new(root, SlotId(NonZeroU128::MIN));
    let campaign = Campaign::new(NonZeroU128::MIN, "route", "Маяк").unwrap();
    let initial = insert(&mut inner, Snapshot::first(campaign)).await.unwrap();
    let mut before = advance(&mut inner, &initial, CampaignCommand::BeginExpedition)
        .await
        .unwrap();
    for steps in [11, 17] {
        before = advance(&mut inner, &before, victory(&before, steps))
            .await
            .unwrap();
    }

    let mut slot = InterruptedSlot {
        inner,
        interrupt: Some(interrupt),
    };
    let command = victory(&before, 23);
    assert!(matches!(
        advance(&mut slot, &before, command.clone()).await,
        Err(StoreError::Unconfirmed(_))
    ));
    (slot, before, command)
}

async fn assert_single_reward(
    slot: &mut InterruptedSlot,
    before: &Loaded,
    command: CampaignCommand,
) {
    let saved = load(slot).await.unwrap().unwrap();
    let campaign = saved.snapshot().campaign();
    let route = campaign.expedition();
    let result = route.last().unwrap();
    let reward = result.reward.unwrap();
    assert_eq!(
        saved.snapshot().revision(),
        before.snapshot().revision() + 1
    );
    assert_eq!(route.active(), None);
    assert_eq!(result.attempt, checkpoint(before).attempt);
    assert_eq!(route.gold(), reward.gold);
    assert_eq!(campaign.founder().total_experience(), reward.experience);
    assert_eq!(campaign.founder().storage(), &[reward.weapon]);

    assert!(matches!(
        advance(slot, &saved, command).await,
        Err(StoreError::Rejected(InvalidCampaign::Expedition(
            ExpeditionError::StaleResult
        )))
    ));
    assert_eq!(
        load(slot).await.unwrap().unwrap().snapshot(),
        saved.snapshot()
    );
}

#[tokio::test(flavor = "current_thread")]
async fn обрыв_до_записи_должен_сохранить_точку_для_однократного_завершения() {
    let root = tempdir().unwrap();
    let (mut slot, before, command) =
        interrupt_final_victory(root.path(), Interrupt::BeforeWrite).await;
    let resumed = load(&mut slot).await.unwrap().unwrap();
    assert_eq!(resumed.snapshot(), before.snapshot());
    assert_eq!(checkpoint(&resumed).encounter, ENCOUNTERS);

    advance(&mut slot, &resumed, command.clone()).await.unwrap();
    assert_single_reward(&mut slot, &before, command).await;
}

#[tokio::test(flavor = "current_thread")]
async fn обрыв_после_записи_не_должен_допустить_повторную_выдачу() {
    let root = tempdir().unwrap();
    let (mut slot, before, command) =
        interrupt_final_victory(root.path(), Interrupt::AfterWrite).await;
    assert_single_reward(&mut slot, &before, command).await;
}
