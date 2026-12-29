//! Подключение только к локальному испытательному проекту. Не используется в R01.
pub use guild_profiles::Snapshot as Legacy;
pub use guild_systems as domain;
pub mod arena;
#[cfg(feature = "prototypes")]
pub mod bench;
mod bonus;
pub mod book;
pub mod company;
mod contracts;
#[cfg(feature = "engine")]
mod engine;
#[cfg(feature = "prototypes")]
pub mod exchange;
pub mod gear;
pub mod gear_page;
#[cfg(any(test, feature = "prototypes"))]
pub mod groups;
pub mod library;
#[cfg(any(test, feature = "prototypes"))]
pub mod lineup;
pub mod names;
#[cfg(any(test, feature = "prototypes"))]
pub mod path_choices;
pub mod progress;
pub mod review;
#[cfg(any(test, feature = "prototypes"))]
pub mod route_memory;
pub mod session;
#[cfg(any(test, feature = "prototypes"))]
pub mod signals;
pub mod smith;
pub mod store;
pub mod transfer;
pub mod trial;
pub mod wire;
pub mod worker;
#[cfg(feature = "engine")]
#[allow(unsafe_code)]
mod entry {
    use godot::prelude::*;
    struct GuildStudioExtension;
    // SAFETY: godot-rust owns registration and teardown. No unmanaged callbacks.
    #[gdextension]
    unsafe impl ExtensionLibrary for GuildStudioExtension {}
}
