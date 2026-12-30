use thiserror::Error;

// Negotiated only for pinned, mutually authenticated LocalSendUp v2 transfers.
pub(crate) const PART_BYTES: usize = 1024 * 1024;
pub(crate) const MIN_PARALLEL: u64 = 4 * PART_BYTES as u64;
pub(crate) const LANES: usize = 3;
pub(crate) const USB_LANES: usize = 6;

pub mod client;
pub mod dto;
pub mod dto_v2;
pub mod server;
pub mod state;

#[derive(Debug, Error)]
#[error("{status};{message:?}")]
pub struct StatusCodeError {
    pub status: u16,
    pub message: Option<String>,
}
