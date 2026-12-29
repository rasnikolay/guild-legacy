//! Крупный каталог отдаём только при входе в круг. Ключ относится к текущему
//! показу развития в этой кампании и сбрасывается после любого нового выбора.
use super::{Command, STALE, Session, Value, json};
use guild_systems::circle::{self, Change, Gift, Talent};

mod art;

fn effect(t: Talent) -> String {
    let n = t.value();
    match t.gift {
        Gift::Heart => "После первого изучения каждый уровень даёт всем героям +1 здоровья и сокращает откат активных приёмов на 1% (до 25%).".into(),
        Gift::Attack => format!("Атака +{n}. Увеличивает урон обычного удара и приёмов, которые зависят от атаки."),
        Gift::Health => format!("Максимум здоровья в бою +{n}."),
        Gift::Single => format!("Обычный удар наносит на {n} больше урона, когда остался один противник."),
        Gift::Group => format!("Обычный удар наносит на {n} больше урона, пока живы несколько противников."),
        Gift::Shield => format!("Урон обычного удара по противнику со щитом +{n}."),
        Gift::Vanguard => format!("Атака +{n}, здоровье +{}.",3*n),
        Gift::Duel => format!("Обычный удар по последнему врагу +{n}. По цели со щитом ещё +{n}."),
        Gift::Guard => format!("Здоровье +{}. Урон обычного удара по цели со щитом +{n}.",4*n),
        Gift::Volley => format!("Атака +{n}. Урон обычного удара против группы ещё +{n}."),
        Gift::Rally => format!("Здоровье +{}. Урон обычного удара по любой цели +{n}.",2*n),
        Gift::Echo => "В каждом зале первый активный приём сразу готов к повтору. После повтора его откат удваивается.".into(),
        gift => {
            let when=match gift {
                Gift::Metal|Gift::Caravan=>"за победу",
                Gift::Leader=>"за победу с основателем",
                Gift::Alone | Gift::Watch=>"за победу в одиночку",
                Gift::Exchange=>"за победу основателя со спутниками",
                Gift::Together=>"за победу группой",
                Gift::Escort=>"за победу со спутником",
                _=>unreachable!(),
            };
            format!("+{n} долей металла {when} в вылазке. Каждые 100 долей дают 1 металл в казну.")
        }
    }
}

impl Session {
    fn circle_key(&self) -> String {
        format!(
            "{}:circle:{}:{}",
            self.prefix,
            self.selected_hero.get(),
            self.state.revision
        )
    }

    pub(super) fn guild_circle(&mut self, message: &str) -> Result<Value, String> {
        let mut reply = self.development(message)?;
        let s = &self.state;
        let c = &s.circle;
        let wins = s.treasury.wins();
        let nodes: Vec<_> = circle::TALENTS
            .iter()
            .enumerate()
            .map(|(i, &t)| {
                let (name, x, y, icon) = art::NODES[i];
                json!({"id":i,"name":name,"x":f64::from(x)/10.0,"y":f64::from(y)/10.0,
                "tier":t.tier,"group":t.group,"icon":icon,"rank":c.rank(i as u16),
                "max":t.max,"cost":t.cost,"effect":effect(t)})
            })
            .collect();
        let level = circle::level(wins);
        let bonus = if c.attuned() == 0 {
            "Изучите первый талант, чтобы усилить всех героев".to_owned()
        } else {
            format!(
                "Всем героям +{} здоровья · откат −{}%",
                c.attuned(),
                c.attuned().min(25)
            )
        };
        let b = c.bonuses(self.selected_hero);
        reply["view"]["circle"] = json!({
            "hero": self.selected_hero.get().to_string(), "name":s.guild, "key":self.circle_key(),
            "level":level, "bonus":bonus, "attuned":c.attuned(),
            "points":c.points(wins), "spent":c.spent(), "locked":circle::locked(s).unwrap_or_default(),
            "edges":circle::LINKS.as_slice(), "nodes":nodes, "message":message,
            "metal":c.metal_parts(), "total_ranks":circle::ALL_RANKS,
            "income":circle::earned(wins) < circle::ALL_POINTS,
            "current":{"attack":b.attack,"health":b.health,"single":b.single,"group":b.group,"shield":b.shield,"pace":b.pace,"echo":b.echo},
            "metal_solo": c.harvest(1,true), "metal_group":c.harvest(2,true),
            "metal_ally":c.harvest(1,false), "metal_escorts":c.harvest(2,false),
        });
        Ok(reply)
    }

    pub(super) fn circle_change(&mut self, key: &str, change: Change) -> Result<Value, String> {
        if key != self.circle_key() {
            return Err(STALE.into());
        }
        let message = match change {
            Change::Reset => "Очки возвращены. Можно выбрать новый путь.",
            Change::Learn { .. } => "Усиления гильдии сохранены.",
        };
        self.commit(Command::Circle(change))?;
        self.guild_circle(message)
    }
}

#[cfg(test)]
mod tests;
