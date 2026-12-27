use guild_core::{
    Campaign, CampaignCommand, InvalidCampaign,
    battle::BattleOutcome::{Defeat, Victory},
    expedition::{ENCOUNTERS, Expedition, ExpeditionError},
};
use std::num::NonZeroU128;

fn legacy() -> Campaign {
    Campaign::new(NonZeroU128::MIN, "first", "Ива").unwrap()
}

fn named(founder_name: &str) -> Result<Campaign, InvalidCampaign> {
    let base = legacy();
    Campaign::restore(
        base.id(),
        base.story(),
        base.guild_name(),
        founder_name,
        base.founder().clone(),
        Expedition::default(),
    )
}

fn win_encounter(campaign: &mut Campaign) {
    let point = campaign.expedition().active().unwrap();
    campaign
        .apply(CampaignCommand::FinishEncounter {
            point,
            outcome: Victory,
            steps: 10,
        })
        .unwrap();
}

fn after_victory() -> Campaign {
    let mut campaign = named("Лин").unwrap();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    for _ in 0..ENCOUNTERS {
        win_encounter(&mut campaign);
    }
    campaign
}

#[test]
fn кампания_без_данных_основателя_должна_получить_имя_и_пустой_маршрут() {
    let campaign = legacy();
    assert_eq!(campaign.founder_name(), "Рен");
    assert_eq!(campaign.expedition(), &Expedition::default());
}

#[test]
fn кампания_без_маршрута_должна_сохранить_прежний_прогресс_основателя() {
    let mut founder = legacy().founder().clone();
    founder.gain_experience(17);
    let campaign =
        Campaign::with_founder(NonZeroU128::MIN, "first", "Ива", founder.clone()).unwrap();
    assert_eq!(campaign.founder(), &founder);
    assert_eq!(campaign.founder_name(), "Рен");
    assert_eq!(campaign.expedition(), &Expedition::default());
}

#[test]
fn переименование_гильдии_не_должно_менять_имя_основателя() {
    let mut campaign = named("  Лин  ").unwrap();
    campaign
        .apply(CampaignCommand::RenameGuild("Клён".into()))
        .unwrap();
    assert_eq!(campaign.guild_name(), "Клён");
    assert_eq!(campaign.founder_name(), "Лин");
}

#[test]
fn кампания_должна_отклонять_пустое_имя_основателя() {
    assert_eq!(named("   "), Err(InvalidCampaign::Name));
}

#[test]
fn кампания_должна_отклонять_управляющие_символы_до_обрезки_пробелов() {
    assert_eq!(named("Лин\n"), Err(InvalidCampaign::Name));
}

#[test]
fn кампания_должна_ограничивать_имя_основателя_в_байтах() {
    let limit = "Я".repeat(512);
    assert_eq!(named(&limit).unwrap().founder_name(), limit);
    assert_eq!(named(&(limit + "а")), Err(InvalidCampaign::Name));
}

#[test]
fn восстановление_должно_позволить_продолжить_поход_без_нового_старта() {
    let mut campaign = after_victory();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    win_encounter(&mut campaign);
    let point = campaign.expedition().active().unwrap();
    let mut restored = Campaign::restore(
        campaign.id(),
        campaign.story(),
        campaign.guild_name(),
        campaign.founder_name(),
        campaign.founder().clone(),
        campaign.expedition().clone(),
    )
    .unwrap();
    assert_eq!(restored, campaign);

    restored
        .apply(CampaignCommand::FinishEncounter {
            point,
            outcome: Defeat,
            steps: 17,
        })
        .unwrap();
    let result = restored.expedition().last().unwrap();
    assert_eq!(result.attempt, point.attempt);
    assert_eq!(result.outcome, Defeat);
    assert_eq!(result.encounter, 2);
    assert_eq!(result.steps, 10 + 17);
}

#[test]
fn восстановление_должно_отклонять_несовместимые_версии_похода_и_основателя() {
    let campaign = after_victory();
    assert_eq!(
        Campaign::restore(
            campaign.id(),
            campaign.story(),
            campaign.guild_name(),
            campaign.founder_name(),
            legacy().founder().clone(),
            campaign.expedition().clone(),
        ),
        Err(InvalidCampaign::Expedition(ExpeditionError::InvalidState))
    );
}

#[test]
fn повторный_старт_должен_быть_отклонён_без_изменения_кампании() {
    let mut campaign = after_victory();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    let before = campaign.clone();
    assert_eq!(
        campaign.apply(CampaignCommand::BeginExpedition),
        Err(InvalidCampaign::ExpeditionActive)
    );
    assert_eq!(campaign, before);
}

#[test]
fn отказ_в_завершении_встречи_не_должен_менять_кампанию() {
    let mut campaign = after_victory();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    let mut point = campaign.expedition().active().unwrap();
    point.attempt -= 1;
    let before = campaign.clone();
    assert_eq!(
        campaign.apply(CampaignCommand::FinishEncounter {
            point,
            outcome: Victory,
            steps: 10,
        }),
        Err(InvalidCampaign::Expedition(ExpeditionError::StaleResult))
    );
    assert_eq!(campaign, before);
}
