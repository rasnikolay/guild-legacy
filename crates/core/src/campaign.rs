use thiserror::Error;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Campaign {
    id: std::num::NonZeroU128,
    story: String,
    guild_name: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CampaignCommand {
    RenameGuild(String),
}

fn guild_name(name: &str) -> Result<String, InvalidCampaign> {
    if name.trim().is_empty() || name.len() > 1024 || name.chars().any(char::is_control) {
        return Err(InvalidCampaign::Name);
    }
    Ok(name.trim().to_owned())
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum InvalidCampaign {
    #[error("invalid guild name")]
    Name,
    #[error("invalid story key")]
    Story,
}

impl Campaign {
    /// The caller supplies the identity. Restoring a campaign never generates a new one.
    pub fn new(
        id: std::num::NonZeroU128,
        story: &str,
        name: &str,
    ) -> Result<Self, InvalidCampaign> {
        if story.is_empty()
            || story.len() > 128
            || !story
                .bytes()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || matches!(c, b'_' | b'-'))
        {
            return Err(InvalidCampaign::Story);
        }
        Ok(Self {
            id,
            story: story.to_owned(),
            guild_name: guild_name(name)?,
        })
    }

    pub fn apply(&mut self, command: CampaignCommand) -> Result<(), InvalidCampaign> {
        match command {
            CampaignCommand::RenameGuild(name) => self.guild_name = guild_name(&name)?,
        }
        Ok(())
    }

    pub fn story(&self) -> &str {
        &self.story
    }

    pub fn id(&self) -> std::num::NonZeroU128 {
        self.id
    }

    pub fn guild_name(&self) -> &str {
        &self.guild_name
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::num::NonZeroU128;

    #[test]
    fn профиль_должен_отклонять_пустое_имя() {
        assert_eq!(
            Campaign::new(NonZeroU128::MIN, "first", "   "),
            Err(InvalidCampaign::Name)
        );
    }
}
