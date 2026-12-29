use super::{Book, ENCOUNTERS, HeroId, Loadouts, STALE};

impl Book {
    /// Только в черновике победы. Повтор команды отсекает ключ ревизии главы.
    /// Последний зал похода остаётся независимым от счётчика побед главы.
    pub fn credit_chapter(
        &mut self,
        set: &Loadouts,
        uses: [u32; 4],
        schools: [u32; 2],
        healing: [u32; 4],
    ) -> Result<(), &'static str> {
        if uses == [0; 4] && schools == [0; 2] && healing == [0; 4] {
            return Ok(());
        }
        let hero = set.owner();
        let battles = self.chapter_count(hero).checked_add(1).ok_or(STALE)?;
        self.credit_actions(hero, uses, schools, healing, set.selection(), set.reserve())?;
        self.chapter_battles.insert(hero, battles);
        Ok(())
    }

    fn chapter_count(&self, hero: HeroId) -> u64 {
        self.chapter_battles.get(&hero).copied().unwrap_or_default()
    }

    pub(super) fn battle_limit(&self, hero: HeroId) -> Result<u128, &'static str> {
        let record = self.heroes.get(&hero).ok_or(STALE)?;
        let rooms = match record.last {
            None => 0,
            Some((n, room)) if n > 0 && (1..=ENCOUNTERS).contains(&room) => {
                (u128::from(n) - 1) * u128::from(ENCOUNTERS) + u128::from(room)
            }
            _ => return Err(STALE),
        };
        Ok(rooms + u128::from(self.chapter_count(hero)))
    }

    pub(super) fn check_chapter_counts(&self) -> Result<(), &'static str> {
        for (&hero, &chapters) in &self.chapter_battles {
            let record = self.heroes.get(&hero).ok_or(STALE)?;
            let h = self.support.healing(hero);
            let effects = record
                .mastery
                .into_iter()
                .chain(self.schools.uses(hero))
                .chain([h.mastery, h.received])
                .map(u128::from)
                .sum::<u128>();
            if chapters == 0 || u128::from(chapters) > effects {
                return Err(STALE);
            }
        }
        Ok(())
    }
}
