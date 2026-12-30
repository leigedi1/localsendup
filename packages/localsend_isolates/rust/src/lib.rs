#[cfg(any(windows, target_os = "android"))]
mod aoa;
pub mod api;
mod frb_generated;
#[cfg(target_os = "android")]
mod online;
#[cfg(any(target_os = "android", test))]
pub(crate) mod online_proto;
mod util;
