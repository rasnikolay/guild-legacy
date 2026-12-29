use super::*;
use guild_profiles::{Change, Slot};

enum Interrupt {
    Before,
    After,
    Other,
}
struct InterruptedSlot(LocalSlot, Interrupt);

impl Slot for InterruptedSlot {
    fn id(&self) -> SlotId {
        self.0.id()
    }
    async fn read_payload(&mut self) -> Result<Option<Vec<u8>>, StoreError> {
        self.0.read_payload().await
    }
    async fn apply(&mut self, change: Change) -> Result<(), StoreError> {
        match self.1 {
            Interrupt::Before => (),
            Interrupt::After => self.0.apply(change).await?,
            Interrupt::Other => {
                let active = load(&mut self.0).await?.unwrap();
                advance(
                    &mut self.0,
                    &active,
                    CampaignCommand::RenameGuild("Other".into()),
                )
                .await?;
            }
        }
        Err(StoreError::Unconfirmed("test".into()))
    }
}

async fn last(root: PathBuf, mode: Interrupt) -> (Session, InterruptedSlot, Ticket) {
    let mut game = Session::default();
    game.execute(Command::Init(root.clone())).await.unwrap();
    game.execute(Command::Begin).await.unwrap();
    for _ in 1..ENCOUNTERS {
        game.execute(Command::Finish {
            ticket: game.ticket().unwrap(),
            outcome: BattleOutcome::Victory,
            steps: 20,
        })
        .await
        .unwrap();
    }
    let slot = LocalSlot::new(root, game.current.as_ref().unwrap().0);
    let ticket = game.ticket().unwrap();
    (game, InterruptedSlot(slot, mode), ticket)
}
fn finish(ticket: Ticket) -> CampaignCommand {
    CampaignCommand::FinishEncounter {
        point: ticket.point,
        outcome: BattleOutcome::Victory,
        steps: 30,
    }
}

#[test]
fn при_ошибке_до_замены_должна_остаться_исходная_точка() {
    with_catalog(async |root| {
        let (mut game, mut slot, ticket) = last(root, Interrupt::Before).await;
        assert!(
            game.commit_to(&mut slot, finish(ticket))
                .await
                .unwrap_err()
                .contains("прежняя запись")
        );
        assert_eq!(game.ticket().unwrap().point, ticket.point);
        assert!(game.ticket() != Some(ticket));
        assert!(game.view(false).unwrap().last.is_none());
    });
}

#[test]
fn при_ошибке_после_замены_должен_остаться_один_видимый_итог() {
    with_catalog(async |root| {
        let (mut game, mut slot, ticket) = last(root, Interrupt::After).await;
        assert_eq!(
            game.commit_to(&mut slot, finish(ticket)).await,
            Ok(Write::VisibleUnconfirmed)
        );
        let shown = game.view(false).unwrap();
        assert_eq!(shown.last.unwrap().steps, 70);
        assert!(
            game.execute(Command::Finish {
                ticket,
                outcome: BattleOutcome::Victory,
                steps: 30
            })
            .await
            .is_err()
        );
        let saved = load(&mut slot).await.unwrap().unwrap();
        assert_eq!(saved.snapshot().revision(), ticket.revision + 1);
        assert_eq!(saved.snapshot().campaign().expedition().last(), shown.last);
    });
}

#[test]
fn посторонняя_версия_не_должна_подтверждать_результат() {
    with_catalog(async |root| {
        let (mut game, mut slot, ticket) = last(root, Interrupt::Other).await;
        assert_eq!(
            game.commit_to(&mut slot, finish(ticket)).await.err(),
            Some(message(StoreError::Conflict))
        );
        assert_eq!(game.view(false).unwrap().guild, "Other");
        assert!(game.view(false).unwrap().last.is_none());
    });
}
