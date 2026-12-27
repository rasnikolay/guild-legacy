use guild_profiles::{Change, Slot, SlotId, StoreError};
use sqlx::PgConnection;

/// Uses the caller's connection, including any active transaction.
pub struct PostgresSlot<'a> {
    connection: &'a mut PgConnection,
    id: SlotId,
}

impl<'a> PostgresSlot<'a> {
    pub fn new(connection: &'a mut PgConnection, id: SlotId) -> Self {
        Self { connection, id }
    }
}

impl Slot for PostgresSlot<'_> {
    fn id(&self) -> SlotId {
        self.id
    }

    async fn read_payload(&mut self) -> Result<Option<Vec<u8>>, StoreError> {
        let data: Option<Vec<u8>> =
            sqlx::query_scalar("SELECT payload FROM campaign_slots WHERE slot_id = $1")
                .bind(self.id.to_string())
                .fetch_optional(&mut *self.connection)
                .await
                .map_err(StoreError::storage)?;
        Ok(data)
    }

    async fn apply(&mut self, change: Change) -> Result<(), StoreError> {
        let id = self.id.to_string();
        let data = change.payload();
        let query = if let Some(expected) = change.expected() {
            sqlx::query(
                "UPDATE campaign_slots SET previous = payload, payload = $2
                WHERE slot_id = $1 AND payload = $3",
            )
            .bind(id)
            .bind(data)
            .bind(expected)
        } else {
            sqlx::query(
                "INSERT INTO campaign_slots (slot_id, payload) VALUES ($1, $2)
                ON CONFLICT (slot_id) DO NOTHING",
            )
            .bind(id)
            .bind(data)
        };
        let result = query
            .execute(&mut *self.connection)
            .await
            .map_err(|e| StoreError::Unconfirmed(Box::new(e)))?;
        if result.rows_affected() != 1 {
            return Err(StoreError::Conflict);
        }
        Ok(())
    }
}
