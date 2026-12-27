use std::num::NonZeroU128;

use guild_postgres::PostgresSlot;
use guild_profiles::{SlotId, contract};
use sqlx::{Executor, PgPool, Postgres, Transaction};

// Hard-coded test endpoint, per-connection TEMP schema and rollback. Never use DATABASE_URL here.
async fn isolated() -> Transaction<'static, Postgres> {
    let pool = PgPool::connect("postgresql://guild_legacy@127.0.0.1:5433/guild_legacy_test")
        .await
        .expect("test PostgreSQL 18 on port 5433");
    let mut tx = pool.begin().await.unwrap();
    let ok: bool = sqlx::query_scalar("SELECT current_database() = 'guild_legacy_test'
        AND current_user = 'guild_legacy' AND current_setting('server_version_num')::integer / 10000 = 18")
        .fetch_one(&mut *tx).await.unwrap();
    assert!(ok, "unexpected test database");
    tx.execute("SET LOCAL search_path TO pg_temp")
        .await
        .unwrap();
    tx.execute(include_str!("../migrations/0001_campaign_slots.sql"))
        .await
        .unwrap();
    let temporary: bool = sqlx::query_scalar(
        "SELECT relpersistence = 't' AND relnamespace = pg_my_temp_schema()
        FROM pg_class WHERE oid = 'campaign_slots'::regclass",
    )
    .fetch_one(&mut *tx)
    .await
    .unwrap();
    assert!(temporary);
    tx
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "requires local PostgreSQL 18"]
async fn база_должна_сохранять_последнюю_ревизию() {
    let mut tx = isolated().await;
    contract::round_trip(&mut PostgresSlot::new(&mut tx, SlotId(NonZeroU128::MIN))).await;
    tx.rollback().await.unwrap();
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "requires local PostgreSQL 18"]
async fn база_должна_заметить_расхождение_равных_ревизий() {
    let mut tx = isolated().await;
    contract::reject_divergence(&mut PostgresSlot::new(&mut tx, SlotId(NonZeroU128::MIN))).await;
    tx.rollback().await.unwrap();
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "requires local PostgreSQL 18"]
async fn база_не_должна_затирать_занятое_место_при_импорте() {
    let mut tx = isolated().await;
    contract::reject_reimport(&mut PostgresSlot::new(&mut tx, SlotId(NonZeroU128::MIN))).await;
    tx.rollback().await.unwrap();
}
