//! Parallel upload over the existing pinned v2 client. One sequential reader also
//! supports SAF pipes, which cannot be reopened or randomly sought.
use super::{ClientError, ResponseExt};
use crate::http::{LANES, MIN_PARALLEL, PART_BYTES, USB_LANES};
use crate::model::transfer::FileStream;
use bytes::{Bytes, BytesMut};
use futures_util::StreamExt;
use reqwest::{Client, StatusCode};
use std::collections::VecDeque;
use std::time::Duration;
use tokio_util::task::AbortOnDropHandle;

pub(super) fn negotiated_size(token: &str) -> Option<u64> {
    let (size, nonce) = token.strip_prefix("lsu1.")?.split_once('.')?;
    uuid::Uuid::parse_str(nonce).ok()?;
    size.parse().ok().filter(|size| *size >= MIN_PARALLEL)
}

// Only repeat the exact same chunk, never a prepare request or an entire file.
async fn post(
    client: &Client,
    url: &str,
    part: &str,
    hash: &str,
    bytes: Bytes,
) -> Result<Option<reqwest::Response>, ClientError> {
    for retry in 0..=5 {
        if retry > 0 {
            tokio::time::sleep(Duration::from_millis(250 << retry)).await;
        }
        let response = client
            .post(url)
            .header("x-lsu-part", part)
            .header("x-lsu-sha256", hash)
            .header("Content-Length", bytes.len().to_string())
            .timeout(Duration::from_secs(35))
            .body(bytes.clone())
            .send()
            .await;
        match response {
            Ok(res) if res.status() == StatusCode::OK => return Ok(Some(res)),
            Ok(res) if res.status() == StatusCode::NO_CONTENT => return Ok(None),
            Ok(res)
                if retry < 5
                    && matches!(
                        res.status(),
                        StatusCode::TOO_MANY_REQUESTS | StatusCode::SERVICE_UNAVAILABLE
                    ) =>
            {
                continue;
            }
            Ok(res) => return res.into_error().await,
            Err(_) if retry < 5 => continue,
            Err(error) => return Err(error.without_url().into()),
        }
    }
    unreachable!()
}

async fn send_part(
    client: Client,
    url: String,
    index: u64,
    data: Bytes,
    resume: bool,
) -> Result<u64, ClientError> {
    let hash = crate::crypto::hash::sha256_hex(&data);
    let part = index.to_string();
    let len = data.len() as u64;
    if resume
        && post(&client, &url, &part, &hash, Bytes::new())
            .await?
            .is_some()
    {
        return Ok(len);
    }
    if post(&client, &url, &part, &hash, data).await?.is_none() {
        return Err(anyhow::anyhow!("Missing chunk acknowledgement").into());
    }
    Ok(len)
}

// Keep the retry window bounded by the oldest unacknowledged offset.
// Dropping the queue on error/cancel stops all outstanding requests.
async fn collect(
    tasks: &mut VecDeque<AbortOnDropHandle<Result<u64, ClientError>>>,
) -> Result<u64, ClientError> {
    tasks
        .pop_front()
        .expect("active lane")
        .await
        .map_err(anyhow::Error::from)?
}

// A legacy receiver only accepts three outstanding parts. Never expand its
// retry window unless a USB receiver explicitly advertised a larger one.
fn window(value: Option<&str>) -> usize {
    value
        .and_then(|s| s.parse::<usize>().ok())
        .filter(|n| (LANES..=USB_LANES).contains(n))
        .unwrap_or(LANES)
}

pub(super) async fn send(
    client: &Client,
    url: String,
    mut source: FileStream,
    size: u64,
    progress: impl Fn(u64),
) -> Result<(), ClientError> {
    // Avoid a second round trip for every block beyond the checkpoint.
    let start = post(client, &url, "start", "", Bytes::new()).await?;
    let lanes = window(
        start
            .as_ref()
            .and_then(|r| r.headers().get("x-lsu-lanes")?.to_str().ok()),
    );
    let cached = start
        .and_then(|res| {
            res.headers()
                .get("x-lsu-cached-bytes")?
                .to_str()
                .ok()?
                .parse::<u64>()
                .ok()
        })
        .unwrap_or(0)
        .min(size);
    let mut tasks = VecDeque::new();
    let mut unread = Bytes::new();
    let mut offset = 0;
    let mut acked = 0;
    while offset < size {
        let want = (size - offset).min(PART_BYTES as u64) as usize;
        let mut buffer = BytesMut::new();
        let data = loop {
            if unread.is_empty() {
                let Some(next) = source.next().await else {
                    return Err(std::io::Error::from(std::io::ErrorKind::UnexpectedEof).into());
                };
                unread = next?;
                if unread.len() as u64 > size - offset - buffer.len() as u64 {
                    return Err(anyhow::anyhow!("File size changed during transfer").into());
                }
            }
            if buffer.is_empty() && unread.len() >= want {
                break unread.split_to(want);
            }
            let n = (want - buffer.len()).min(unread.len());
            if buffer.is_empty() {
                buffer.reserve(want);
            }
            buffer.extend_from_slice(&unread.split_to(n));
            if buffer.len() == want {
                break buffer.freeze();
            }
        };
        let index = offset / PART_BYTES as u64;
        offset += want as u64;
        let last = offset == size;
        if last {
            while let Some(next) = source.next().await {
                if !next?.is_empty() {
                    return Err(anyhow::anyhow!("File grew during transfer").into());
                }
            }
        }
        // The last acknowledgement is the result of the original file writer,
        // including its optional SHA-256 check. Never race it against an earlier retry.
        while tasks.len() >= lanes || (last && !tasks.is_empty()) {
            acked += collect(&mut tasks).await?;
            progress(acked);
        }
        tasks.push_back(AbortOnDropHandle::new(tokio::spawn(send_part(
            client.clone(),
            url.clone(),
            index,
            data,
            offset <= cached,
        ))));
    }
    while !tasks.is_empty() {
        acked += collect(&mut tasks).await?;
        progress(acked);
    }
    Ok(())
}

#[test]
fn legacy_and_invalid_windows_stay_bounded() {
    for hint in [
        None,
        Some("0"),
        Some("7"),
        Some("-1"),
        Some("999999999999999999999"),
    ] {
        assert_eq!(window(hint), 3);
    }
    assert_eq!(window(Some("6")), 6);
}
