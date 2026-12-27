//! GDExtension entry point. Keep the ABI boundary here.
use godot::prelude::*;

#[allow(unsafe_code)]
mod entry {
    use godot::prelude::*;
    struct GuildExtension;

    // SAFETY: gdext manages the extension lifecycle. No custom callbacks or external pointers.
    #[gdextension]
    unsafe impl ExtensionLibrary for GuildExtension {}
}

use guild_core::{Encounter, Playback, diagnostics::Probe};

/// One object per diagnostic run. A speed change never reconstructs an encounter.
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct GuildRuntime {
    base: Base<RefCounted>,
    #[init(val = Encounter::new(Probe::default(), 17))]
    probe: Encounter<Probe>,
}

#[godot_api]
impl GuildRuntime {
    #[func]
    fn probe_issue(&mut self, command: u32) {
        self.probe.issue(command);
    }

    #[func]
    fn probe_pulse(&mut self, speed: i64) -> PackedStringArray {
        let playback = match speed {
            0 => Playback::Paused,
            1 => Playback::Normal,
            2 => Playback::Double,
            4 => Playback::Quad,
            _ => {
                godot_error!("Unsupported playback speed");
                return PackedStringArray::new();
            }
        };
        self.probe
            .pulse(playback)
            .into_iter()
            .map(|trace| GString::from(format!("{trace:016x}").as_str()))
            .collect()
    }
}
