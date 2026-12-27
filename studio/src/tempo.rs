//! Настройки выбирают темп только при отправлении. Каждая вылазка получает
//! собственное значение, которое не зависит от того, за кем наблюдают.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum Speed {
    Normal = 1,
    Double = 2,
    Quad = 4,
}

impl TryFrom<u8> for Speed {
    type Error = &'static str;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            1 => Ok(Self::Normal),
            2 => Ok(Self::Double),
            4 => Ok(Self::Quad),
            _ => Err("Выберите скорость ×1, ×2 или ×4."),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Defaults {
    pub new: Speed,
    pub cleared: Speed,
}

impl Default for Defaults {
    fn default() -> Self {
        Self {
            new: Speed::Normal,
            cleared: Speed::Double,
        }
    }
}

impl Defaults {
    pub fn watched(self, cleared: bool) -> Playback {
        Playback {
            speed: if cleared { self.cleared } else { self.new },
            paused: false,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Playback {
    pub speed: Speed,
    pub paused: bool,
}

impl Playback {
    pub const BACKGROUND: Self = Self {
        speed: Speed::Double,
        paused: false,
    };

    pub fn rate(self) -> u8 {
        if self.paused { 0 } else { self.speed as u8 }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn три_похода_должны_сохранять_свой_темп_при_смене_обзора() {
        let defaults = Defaults {
            cleared: Speed::Quad,
            ..Defaults::default()
        };
        let mut runs = [
            defaults.watched(false),
            defaults.watched(true),
            Playback::BACKGROUND,
        ];
        runs[0].paused = true;
        assert_eq!(runs.map(Playback::rate), [0, 4, 2]);
        runs[0].paused = false;
        assert_eq!(runs.map(Playback::rate), [1, 4, 2]);
    }
}
