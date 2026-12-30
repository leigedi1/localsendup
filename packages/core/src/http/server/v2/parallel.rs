//! Negotiated extension to v2 upload. Authorization is shared with the existing
//! session. Only an accepted mTLS sender can start or resume the file.
use super::*;
use crate::crypto::hash::sha256_hex;
use crate::http::{LANES, PART_BYTES, USB_LANES};
use bytes::{Bytes, BytesMut};
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use std::collections::BTreeMap;
use std::time::Duration;
use tokio::sync::{Semaphore, mpsc};
use tokio::time::timeout;
use tokio_stream::wrappers::ReceiverStream;

mod cache;
use cache::Cache;

pub(crate) struct Pipe {
    peer: String,
    lanes: usize,
    tx: Option<mpsc::Sender<Part>>,
    slots: Arc<Semaphore>,
}

impl Pipe {
    pub(crate) fn new(peer: &str, usb: bool) -> Self {
        let lanes = if usb { USB_LANES } else { LANES };
        Self {
            lanes,
            peer: peer.into(),
            tx: None,
            slots: Arc::new(Semaphore::new(lanes + 1)),
        }
    }
    pub(crate) fn reset(&mut self) {
        self.tx = None;
    }
}

struct Part {
    index: u64,
    data: Bytes,
    digest: String,
    receipt: String,
    cached: bool,
    ack: oneshot::Sender<StatusCode>,
}

fn reply(status: StatusCode) -> Result<Response<BoxedBody>, AppError> {
    if !status.is_success() {
        return Err(AppError::Status(status));
    }
    let mut res = Response::new(empty_body());
    *res.status_mut() = status;
    Ok(res)
}

async fn read_bounded(req: Request<Incoming>, length: usize) -> Result<Bytes, AppError> {
    let body = async {
        let mut body = req.into_body();
        let mut bytes = BytesMut::with_capacity(length);
        while let Some(frame) = body.frame().await {
            if let Ok(data) = frame?.into_data() {
                if data.len() > length - bytes.len() {
                    return Err(AppError::Status(StatusCode::PAYLOAD_TOO_LARGE));
                }
                bytes.extend_from_slice(&data);
            }
        }
        if bytes.len() != length {
            return Err(AppError::Status(StatusCode::BAD_REQUEST));
        }
        Ok(bytes.freeze())
    };
    timeout(Duration::from_secs(20), body)
        .await
        .map_err(|_| AppError::Status(StatusCode::REQUEST_TIMEOUT))?
}

// A fixed-size upload and an empty reply: no files, disk writes or reflected data.
pub(crate) async fn measure(req: Request<Incoming>) -> Result<Response<BoxedBody>, AppError> {
    match req
        .headers()
        .get("content-length")
        .and_then(|v| v.to_str().ok())
    {
        Some("0") => reply(StatusCode::NO_CONTENT),
        Some("524288") => {
            read_bounded(req, 524288).await?;
            reply(StatusCode::NO_CONTENT)
        }
        _ => Err(AppError::Status(StatusCode::BAD_REQUEST)),
    }
}

pub(super) async fn receive(
    req: Request<Incoming>,
    v2: Arc<V2State>,
    client: RequestClientInfo,
    session_id: &str,
    file_id: &str,
    token: &str,
) -> Result<Response<BoxedBody>, AppError> {
    let peer = client
        .sender_fingerprint("")
        .filter(|_| client.tls)
        .ok_or_else(invalid_token_error)?;
    let field = |name: &str| req.headers().get(name).and_then(|v| v.to_str().ok());
    let part = field("x-lsu-part").unwrap_or("");
    // Only the same authenticated sender can recover a lost final acknowledgement.
    // A receipt is not an authorization to open a file or to write any data.
    let digest = field("x-lsu-sha256").unwrap_or("");
    let receipt = sha256_hex(
        format!(
            "{:?}\0{peer}\0{session_id}\0{file_id}\0{token}\0{part}\0{digest}",
            client.ip
        )
        .as_bytes(),
    );
    if v2
        .receipts
        .lock()
        .await
        .peek(&receipt)
        .is_some_and(|t| t.elapsed() < Duration::from_secs(120))
    {
        return reply(StatusCode::OK);
    }
    let (tx, slots, size, key, lanes) = {
        let mut slot = v2.session.lock().await;
        let Some(SessionStateV2::Active(session)) = slot.as_mut() else {
            return Err(invalid_token_error());
        };
        if session.session_id != session_id || session.sender_ip != client.ip {
            return Err(invalid_token_error());
        }
        let file = session
            .files
            .get_mut(file_id)
            .ok_or_else(invalid_token_error)?;
        let pipe = file.chunks.as_mut().ok_or_else(invalid_token_error)?;
        if file.token != token || pipe.peer != peer {
            return Err(invalid_token_error());
        }
        let key = Cache::key(&peer, &file.dto);
        if part == "start" && file.status == FileStatusV2::Pending {
            let permit = v2
                .chunk_writers
                .clone()
                .try_acquire_owned()
                .map_err(|_| AppError::Status(StatusCode::TOO_MANY_REQUESTS))?;
            let (tx, rx) = mpsc::channel(pipe.lanes);
            pipe.tx = Some(tx);
            file.status = FileStatusV2::InProgress;
            file.attempts = file.attempts.saturating_add(1);
            tokio::spawn(run(
                v2.clone(),
                session_id.to_string(),
                file_id.to_string(),
                file.dto.clone(),
                key.clone(),
                rx,
                permit,
            ));
        }
        if file.status != FileStatusV2::InProgress {
            return Err(invalid_token_error());
        }
        if part == "abort" {
            pipe.reset();
            return reply(StatusCode::NO_CONTENT);
        }
        (
            pipe.tx.clone().ok_or_else(invalid_token_error)?,
            pipe.slots.clone(),
            file.dto.size,
            key,
            pipe.lanes,
        )
    };
    if part == "start" {
        let cached = Cache::length(&key).await;
        if cached.is_some() || lanes > LANES {
            let length = cached.unwrap_or(0);
            let mut response = reply(StatusCode::OK)?;
            response
                .headers_mut()
                .insert("x-lsu-cached-bytes", length.into());
            if lanes > LANES {
                response
                    .headers_mut()
                    .insert("x-lsu-lanes", (lanes as u32).into());
            }
            return Ok(response);
        }
        return reply(StatusCode::NO_CONTENT);
    }
    let _permit = slots
        .try_acquire_owned()
        .map_err(|_| AppError::Status(StatusCode::TOO_MANY_REQUESTS))?;
    let bad = || AppError::Status(StatusCode::BAD_REQUEST);
    let index = part.parse::<u64>().map_err(|_| bad())?;
    let offset = index
        .checked_mul(PART_BYTES as u64)
        .filter(|&n| n < size)
        .ok_or_else(bad)?;
    let length = (size - offset).min(PART_BYTES as u64) as usize;
    let digest = field("x-lsu-sha256")
        .filter(|s| s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit()))
        .ok_or_else(bad)?
        .to_owned();
    let cached = field("content-length") == Some("0");
    let data = if cached {
        let Some(cached) = Cache::read(&key, index, length, &digest).await else {
            return reply(StatusCode::NO_CONTENT);
        };
        cached
    } else {
        let data = read_bounded(req, length).await?;
        if sha256_hex(&data) != digest {
            return reply(StatusCode::UNPROCESSABLE_ENTITY);
        }
        data
    };
    let (ack, rx) = oneshot::channel();
    tx.send(Part {
        index,
        data,
        digest,
        receipt,
        cached,
        ack,
    })
    .await
    .map_err(|_| invalid_token_error())?;
    drop(tx);
    reply(
        rx.await
            .map_err(|_| AppError::Status(StatusCode::INTERNAL_SERVER_ERROR))?,
    )
}

async fn run(
    v2: Arc<V2State>,
    session_id: String,
    file_id: String,
    file: FileDto,
    key: String,
    mut rx: mpsc::Receiver<Part>,
    _permit: tokio::sync::OwnedSemaphorePermit,
) {
    let mut guard = UploadGuard::new(v2.clone(), session_id.clone(), file_id.clone());
    let (target_tx, target_rx) = oneshot::channel();
    let timestamps = file
        .metadata
        .as_ref()
        .map(|m| FileTimestamps {
            modified: m.modified_time(),
            accessed: m.accessed_time(),
        })
        .unwrap_or_default();
    let size = file.size;
    let hash = if v2.verify_checksums {
        file.sha256.clone()
    } else {
        None
    };
    let event = ServerEventV2::FileUpload {
        session_id,
        file_id,
        file,
        target_tx,
    };
    let target = timeout(Duration::from_secs(30), async {
        v2.event_tx.send(event).await.ok()?;
        target_rx.await.ok()
    })
    .await;
    let Ok(Some(target)) = target else {
        return;
    };
    let (chunks, body) = mpsc::channel::<Result<Frame<Bytes>, std::io::Error>>(1);
    let request = Request::new(StreamBody::new(ReceiverStream::new(body)));
    let save = common::save::save_req_to_target(request, target, size, hash.as_deref(), timestamps);
    let mut cache = Cache::open(&key, size).await;
    let feed = async {
        let chunks = chunks;
        let pump = async {
            let lanes = rx.max_capacity();
            let mut next = 0;
            let mut pending = BTreeMap::<u64, Part>::new();
            let mut recent = std::collections::VecDeque::<(u64, String)>::new();
            let total = size.div_ceil(PART_BYTES as u64);
            loop {
                let part = timeout(Duration::from_secs(65), rx.recv()).await.ok()??;
                if part.index < next {
                    let valid = recent
                        .iter()
                        .any(|(i, h)| *i == part.index && h == &part.digest);
                    let _ = part.ack.send(if valid {
                        StatusCode::OK
                    } else {
                        StatusCode::CONFLICT
                    });
                    continue;
                }
                if part.index >= next + lanes as u64 || pending.contains_key(&part.index) {
                    let _ = part.ack.send(StatusCode::TOO_MANY_REQUESTS);
                    continue;
                }
                pending.insert(part.index, part);
                while let Some(part) = pending.remove(&next) {
                    if rx.is_closed() {
                        return None;
                    }
                    // Let the destination consume this immutable block while
                    // its checkpoint is written. Keep backpressure and only ACK
                    // after both operations have completed.
                    let checkpoint = next + 1 < total;
                    let data = part.data;
                    let send = chunks.send(Ok(Frame::data(data.clone())));
                    let (sent, ()) = tokio::join!(send, async {
                        if checkpoint {
                            cache.put(next, &data, part.cached).await;
                        }
                    });
                    sent.ok()?;
                    next += 1;
                    if next == total {
                        return Some((part.ack, part.receipt));
                    }
                    if recent.len() >= lanes {
                        recent.pop_front();
                    }
                    recent.push_back((part.index, part.digest));
                    let _ = part.ack.send(StatusCode::OK);
                }
            }
        };
        let last = pump.await;
        if last.is_none() {
            let _ = chunks
                .send(Err(std::io::Error::from(std::io::ErrorKind::UnexpectedEof)))
                .await;
        }
        last
    };
    // Drop the body sender as soon as the input ends, including on timeout.
    let (last, result) = tokio::join!(feed, save);
    if result == SaveResult::Success {
        if let Some((_, receipt)) = &last {
            v2.receipts
                .lock()
                .await
                .put(receipt.clone(), std::time::Instant::now());
        }
        cache.clear().await;
    }
    guard.finish(result).await;
    if let Some((ack, _)) = last {
        let _ = ack.send(match result {
            SaveResult::Success => StatusCode::OK,
            SaveResult::HashMismatch => StatusCode::UNPROCESSABLE_ENTITY,
            SaveResult::Failed => StatusCode::INTERNAL_SERVER_ERROR,
        });
    }
}
