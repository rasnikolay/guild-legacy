use guild_core::{
    Campaign, CampaignCommand, InvalidCampaign,
    battle::BattleOutcome,
    expedition::{Checkpoint, Expedition, ExpeditionError},
    progression::{Founder, Weapon, WeaponId},
};
use guild_local::{LocalSlot, export_save, preview_import};
use guild_profiles::{Loaded, Slot, SlotId, Snapshot, StoreError, advance, insert, load};
use std::{num::NonZeroU128, path::Path};
use tempfile::tempdir;

const SOURCE: u128 = 1;
const INITIAL_EXPERIENCE: u32 = 90;

fn slot(root: &Path, id: u128) -> LocalSlot {
    LocalSlot::new(root, SlotId(NonZeroU128::new(id).unwrap()))
}

async fn reopen(root: &Path, id: u128) -> Loaded {
    load(&mut slot(root, id)).await.unwrap().unwrap()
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

async fn after_first_encounter(root: &Path) -> Loaded {
    let mut founder = Founder::new(Weapon {
        id: WeaponId(7_u64.try_into().unwrap()),
        damage: 3_u32.try_into().unwrap(),
    });
    founder.gain_experience(INITIAL_EXPERIENCE);
    let campaign = Campaign::restore(
        NonZeroU128::new(42).unwrap(),
        "route",
        "Маяк",
        "Ива",
        founder,
        Expedition::default(),
    )
    .unwrap();
    let mut source = slot(root, SOURCE);
    let initial = insert(&mut source, Snapshot::first(campaign))
        .await
        .unwrap();
    let started = advance(&mut source, &initial, CampaignCommand::BeginExpedition)
        .await
        .unwrap();
    advance(&mut source, &started, victory(&started, 11))
        .await
        .unwrap()
}

async fn save_final_victory(root: &Path) -> (Loaded, CampaignCommand) {
    let first = after_first_encounter(root).await;
    let mut source = slot(root, SOURCE);
    let before = advance(&mut source, &first, victory(&first, 17))
        .await
        .unwrap();
    let command = victory(&before, 23);
    // Игра закрылась после записи. Снимок из ответа до экрана награды не дошёл.
    advance(&mut source, &before, command.clone())
        .await
        .unwrap();
    (before, command)
}

#[tokio::test(flavor = "current_thread")]
async fn повторный_вход_должен_продолжить_ту_же_попытку_со_второй_встречи() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let first = after_first_encounter(root).await;
    let resumed = reopen(root, SOURCE).await;
    assert_eq!(resumed.snapshot(), first.snapshot());
    assert_eq!(checkpoint(&resumed).encounter, 2);

    advance(&mut slot(root, SOURCE), &resumed, victory(&resumed, 17))
        .await
        .unwrap();
    let next = reopen(root, SOURCE).await;
    assert_eq!(next.snapshot().revision(), first.snapshot().revision() + 1);
    assert_eq!(
        checkpoint(&next),
        Checkpoint {
            attempt: checkpoint(&first).attempt,
            encounter: 3,
            completed_steps: 11 + 17,
        }
    );
}

#[tokio::test(flavor = "current_thread")]
async fn после_выхода_до_показа_награды_снимок_должен_содержать_итог_и_одну_выдачу() {
    let dir = tempdir().unwrap();
    let (before, _) = save_final_victory(dir.path()).await;
    let saved = reopen(dir.path(), SOURCE).await;
    let campaign = saved.snapshot().campaign();
    let route = campaign.expedition();
    let result = route.last().unwrap();
    let reward = result.reward.unwrap();

    assert_eq!(
        saved.snapshot().revision(),
        before.snapshot().revision() + 1
    );
    assert_eq!(route.active(), None);
    assert_eq!(result.attempt, checkpoint(&before).attempt);
    assert_eq!(result.encounter, checkpoint(&before).encounter);
    assert_eq!(result.steps, 11 + 17 + 23);
    assert_eq!(result.outcome, BattleOutcome::Victory);
    assert_eq!(route.gold(), reward.gold);
    assert_eq!(
        campaign.founder().total_experience(),
        INITIAL_EXPERIENCE + reward.experience
    );
    assert_eq!(campaign.founder().storage(), &[reward.weapon]);
    assert_eq!(
        campaign.founder().equipped(),
        before.snapshot().campaign().founder().equipped()
    );
}

#[tokio::test(flavor = "current_thread")]
async fn повтор_результата_после_входа_не_должен_изменить_подтверждённый_снимок_и_резерв() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let (before, command) = save_final_victory(root).await;
    let confirmed = reopen(root, SOURCE).await;
    let mut source = slot(root, SOURCE);
    let bytes = source.read_payload().await.unwrap().unwrap();

    assert!(matches!(
        advance(&mut source, &confirmed, command).await,
        Err(StoreError::Rejected(InvalidCampaign::Expedition(
            ExpeditionError::StaleResult
        )))
    ));
    assert_eq!(source.read_payload().await.unwrap(), Some(bytes));
    assert_eq!(
        source.backup().await.unwrap().as_ref(),
        Some(before.snapshot())
    );
}

#[tokio::test(flavor = "current_thread")]
async fn двойной_импорт_должен_сохранить_одну_выдачу_в_каждом_независимом_продолжении() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    save_final_victory(root).await;
    let confirmed = reopen(root, SOURCE).await;
    let path = root.join("итог.glsave");
    export_save(&confirmed, &path).await.unwrap();
    for id in [2, 3] {
        let preview = preview_import(&path).await.unwrap();
        preview.import_into(&mut slot(root, id)).await.unwrap();
        assert_eq!(reopen(root, id).await.snapshot(), confirmed.snapshot());
    }

    let copy = reopen(root, 2).await;
    advance(&mut slot(root, 2), &copy, CampaignCommand::BeginExpedition)
        .await
        .unwrap();
    let continued = reopen(root, 2).await;
    let original = confirmed.snapshot().campaign();
    let next = continued.snapshot().campaign();
    assert_eq!(
        checkpoint(&continued).attempt,
        original.expedition().last().unwrap().attempt + 1
    );
    assert_eq!(next.expedition().last(), original.expedition().last());
    assert_eq!(next.expedition().gold(), original.expedition().gold());
    assert_eq!(next.founder(), original.founder());
    for id in [SOURCE, 3] {
        assert_eq!(reopen(root, id).await.snapshot(), confirmed.snapshot());
    }
}
