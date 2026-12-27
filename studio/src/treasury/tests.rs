use super::{Amount, Cost, GuildProgress, Treasury, TreasuryError};

fn amount(gold: u64, metal: u64) -> Amount {
    Amount { gold, metal }
}

#[test]
fn старт_должен_давать_пустую_казну_без_славы() {
    let start = Treasury::default();
    assert_eq!(start.balance(), amount(0, 0));
    assert_eq!(start.wins(), 0);
    assert_eq!(start.progress(), GuildProgress::Founded);
    assert_eq!(start.progress().level(), 1);
    assert!(!start.progress().forge_unlocked());
}

#[test]
fn первый_успех_должен_дать_награду_и_открыть_кузницу() {
    let won = Treasury::default().after_victory(5).unwrap();
    assert_eq!(won.balance(), amount(5, 2));
    assert_eq!(won.wins(), 1);
    assert_eq!(won.progress(), GuildProgress::Renowned);
    assert_eq!(won.progress().level(), 2);
    assert!(won.progress().forge_unlocked());
}

#[test]
fn повторный_успех_должен_сохранить_металл_и_допустить_точный_предел() {
    let before = Treasury::from_validated(amount(u64::MAX - 7, u64::MAX), u64::MAX - 1);
    let after = before.after_victory(7).unwrap();
    assert_eq!(after.balance(), amount(u64::MAX, u64::MAX));
    assert_eq!(after.wins(), u64::MAX);
    assert_eq!(after.progress(), GuildProgress::Renowned);
}

#[test]
fn перенос_v3_без_побед_должен_сохранить_право_на_первую_награду() {
    let migrated = Treasury::from_validated_v3(0).unwrap();
    assert_eq!(migrated, Treasury::default());
    assert_eq!(migrated.after_victory(7).unwrap().balance(), amount(7, 2));
}

#[test]
fn перенос_v3_должен_зачесть_все_победы_и_одну_порцию_металла() {
    let migrated = Treasury::from_validated_v3(10).unwrap();
    assert_eq!(migrated.wins(), 2);
    assert_eq!(migrated.balance(), amount(10, 2));
    assert_eq!(migrated.progress(), GuildProgress::Renowned);
}

#[test]
fn перенос_v3_не_должен_округлять_неверный_остаток() {
    assert_eq!(
        Treasury::from_validated_v3(7),
        Err(TreasuryError::InvalidV3Gold)
    );
}

#[test]
fn расход_после_переноса_не_должен_возобновлять_первую_выдачу() {
    let migrated = Treasury::from_validated_v3(5).unwrap();
    let spent = migrated.pay(Cost { gold: 5, metal: 2 }).unwrap();
    let restored = Treasury::from_validated(spent.balance(), spent.wins());
    assert_eq!(restored.balance(), amount(0, 0));
    assert!(restored.progress().forge_unlocked());
    let next = restored.after_victory(9).unwrap();
    assert_eq!(next.balance(), amount(9, 0));
    assert_eq!(next.wins(), 2);
    assert_eq!(next.progress(), restored.progress());
}

#[test]
fn текущий_остаток_не_должен_определять_число_побед() {
    let restored = Treasury::from_validated(amount(7, 1), 2);
    assert_eq!(restored.wins(), 2);
    assert_eq!(restored.balance(), amount(7, 1));
}

#[test]
fn платёж_должен_списать_только_заданную_цену_в_новой_казне() {
    let before = Treasury::from_validated(amount(10, 6), 2);
    let paid = before.pay(Cost { gold: 3, metal: 2 }).unwrap();
    assert_eq!(paid.balance(), amount(7, 4));
    assert_eq!(paid.wins(), 2);
    assert_eq!(before.balance(), amount(10, 6));
}

#[test]
fn платёж_не_должен_проходить_до_открытия_кузницы() {
    assert_eq!(
        Treasury::default().pay(amount(3, 2)),
        Err(TreasuryError::ForgeLocked)
    );
}

#[test]
fn разбор_не_должен_проходить_до_открытия_кузницы() {
    assert_eq!(
        Treasury::default().after_salvage(1),
        Err(TreasuryError::ForgeLocked)
    );
}

#[test]
fn платёж_не_должен_списывать_металл_при_нехватке_золота() {
    let before = Treasury::from_validated(amount(2, 5), 1);
    assert_eq!(
        before.pay(amount(3, 2)),
        Err(TreasuryError::InsufficientFunds {
            missing: amount(1, 0)
        })
    );
    assert_eq!(before.balance(), amount(2, 5));
}

#[test]
fn платёж_не_должен_списывать_золото_при_нехватке_металла() {
    let before = Treasury::from_validated(amount(5, 1), 1);
    assert_eq!(
        before.pay(amount(3, 2)),
        Err(TreasuryError::InsufficientFunds {
            missing: amount(0, 1)
        })
    );
    assert_eq!(before.balance(), amount(5, 1));
}

#[test]
fn отказ_должен_показать_оба_дефицита_одновременно() {
    let before = Treasury::from_validated(amount(2, 0), 1);
    assert_eq!(
        before.pay(amount(3, 2)),
        Err(TreasuryError::InsufficientFunds {
            missing: amount(1, 2)
        })
    );
}

#[test]
fn разбор_должен_менять_только_металл_вплоть_до_максимума() {
    let before = Treasury::from_validated(amount(7, u64::MAX - 3), 2);
    let after = before.after_salvage(3).unwrap();
    assert_eq!(after.balance(), amount(7, u64::MAX));
    assert_eq!(after.wins(), 2);
}

#[test]
fn разбор_не_должен_переполнять_запас_металла() {
    let before = Treasury::from_validated(amount(7, u64::MAX), 2);
    assert_eq!(before.after_salvage(1), Err(TreasuryError::MetalOverflow));
}

#[test]
fn зачёт_не_должен_переполнять_счётчик_побед() {
    let before = Treasury::from_validated(amount(0, 0), u64::MAX);
    assert_eq!(before.after_victory(5), Err(TreasuryError::WinsOverflow));
}

#[test]
fn зачёт_не_должен_проходить_при_переполнении_золота() {
    let before = Treasury::from_validated(amount(u64::MAX - 4, 0), 1);
    assert_eq!(before.after_victory(5), Err(TreasuryError::GoldOverflow));
    assert_eq!(before.wins(), 1);
}

#[test]
fn первый_зачёт_не_должен_проходить_при_переполнении_металла() {
    let before = Treasury::from_validated(amount(0, u64::MAX - 1), 0);
    assert_eq!(before.after_victory(5), Err(TreasuryError::MetalOverflow));
    assert_eq!(before.balance(), amount(0, u64::MAX - 1));
    assert_eq!(before.wins(), 0);
}
