//! Отсутствие дополнения оставляет прежние ячейки и старые счётчики как есть.
use guild_systems::{
    ids::HeroId,
    skills::{Book, Healing, Support},
};
use serde::{Deserialize, Serialize};

pub const ENABLED: bool = false;
const BAD: &str = "Некорректная запись лазарета.";
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SavedSupport {
    infirmary: bool,
    by_hero: Vec<(u64, [u64; 4])>,
}
pub fn capture(book: &Book) -> Option<SavedSupport> {
    let s = &book.support;
    (s.infirmary || !s.by_hero.is_empty()).then(|| SavedSupport {
        infirmary: s.infirmary,
        by_hero: s
            .by_hero
            .iter()
            .map(|(hero, h)| (hero.get(), h.counts()))
            .collect(),
    })
}
pub fn restore(book: &mut Book, saved: Option<SavedSupport>) -> Result<(), &'static str> {
    let Some(saved) = saved else {
        book.support = Support::default();
        return Ok(());
    };
    if !saved.infirmary || saved.by_hero.len() > book.heroes.len() {
        return Err(BAD);
    }
    let mut support = Support {
        infirmary: true,
        ..Default::default()
    };
    for (id, counts) in saved.by_hero {
        if support
            .by_hero
            .insert(HeroId::new(id).ok_or(BAD)?, Healing::from_counts(counts))
            .is_some()
        {
            return Err(BAD);
        }
    }
    support.validate(book).map_err(|_| BAD)?;
    book.support = support;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::FOUNDER, skills::Selection};
    #[test]
    fn перенос_должен_сохранить_счётчики_и_отклонить_повтор_владельца() {
        let mut book = Book::default();
        assert!(capture(&book).is_none());
        book.training = true;
        book.support.infirmary = true;
        book.credit_with_healing(
            FOUNDER,
            1,
            1,
            [1, 1, 0, 0],
            [0; 2],
            [3, 3, 1, 1],
            Selection::from_ids([5, 0, 0]).unwrap(),
        )
        .unwrap();
        let mut copy = book.clone();
        copy.support = Support::default();
        let raw = serde_json::to_value(capture(&book)).unwrap();
        restore(&mut copy, serde_json::from_value(raw).unwrap()).unwrap();
        assert_eq!(copy, book);
        let mut saved = capture(&book).unwrap();
        saved.by_hero.push(saved.by_hero[0]);
        assert!(restore(&mut copy, Some(saved)).is_err());
        assert_eq!(copy, book);
    }
}
