#[cfg(unix)]
mod linux;
#[cfg(windows)]
mod windows;

#[cfg(unix)]
use linux as imp;
#[cfg(windows)]
use windows as imp;

pub fn apply(custom_png: Option<&[u8]>) -> anyhow::Result<()> {
    let dir = oneclient_common::paths::config_dir()?.join("app-icon");
    imp::apply(custom_png, &dir)
}
