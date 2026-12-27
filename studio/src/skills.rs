//! Удар по всем занимает первую активную ячейку, базовая атака всегда доступна.
//! Вторая активная ячейка и пассивный эффект выбираются независимо друг от друга.

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Secondary {
    Sweep,
    BraceHit,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Passive {
    Momentum,
    Vigor,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Branch {
    Assault,
    Defense,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Selection {
    pub secondary: Option<Secondary>,
    pub passive: Option<Passive>,
    pub branch: Option<Branch>,
}
