use super::*;
use localsend::http::server::{
    ServerConfigV2, TlsConfig,
    common::save::FileUploadTarget,
    start_with_port,
    v2::{PrepareUploadDecisionV2, ServerEventV2},
    web::WebConfig,
};
use localsend::http::{
    client::{LsHttpClient, LsHttpClientV2},
    dto_v2::{PrepareUploadRequestDtoV2, RegisterDtoV2},
    state::ClientInfo,
};
use localsend::model::{
    discovery::ProtocolType,
    transfer::{FileContent, FileDto},
};
use tokio::sync::oneshot;

#[test]
fn frames_survive_fragmentation_coalescing_and_boundary_sizes() {
    let mut data = BytesMut::new();
    for n in [1, 55, 503, 1015, 4096, MAX_DATA] {
        let f = frame(DATA, 17, &vec![42; n]);
        assert_ne!(f.len() % 64, 0);
        assert!(f.len() < 16384);
        data.extend_from_slice(&f[..f.len() - 1]);
        assert!(decode(&mut data).unwrap().is_none());
        data.extend_from_slice(&f[f.len() - 1..]);
        data.extend_from_slice(&frame(CLOSE, 17, &[]));
        let (op, id, body) = decode(&mut data).unwrap().unwrap();
        assert_eq!((op, id, body.len()), (DATA, 17, n));
        assert_eq!(decode(&mut data).unwrap().unwrap().0, CLOSE);
        assert!(data.is_empty());
    }
    for bytes in [
        vec![0; 9],
        frame(DATA, 0, b"wrong").to_vec(),
        frame(OPEN, 2, b"x").to_vec(),
        frame(DATA, 1, &vec![1; MAX_DATA + 1]).to_vec(),
    ] {
        assert!(decode(&mut BytesMut::from(&bytes[..])).is_err());
    }
}

#[cfg(windows)]
#[test]
#[ignore = "requires an attached, explicitly approved Android test device"]
fn attached_device() {
    let status = io::open(-1, 0);
    println!("USB scan {:?}", status.as_ref().err());
    if std::env::var("LSU_TEST_SWITCH").as_deref() == Ok("yes") {
        assert!(
            matches!(status, Err(-1)),
            "expected one idle Android interface"
        );
        let result = io::open(-1, io::key());
        assert_eq!(result.err(), Some(-4), "AOA switch was not accepted");
    } else {
        assert!(matches!(status, Ok(_) | Err(-1)), "no usable USB interface");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn pinned_transfer_with_negotiated_window_over_emulated_bulk_pipes() {
    let a = localsend::crypto::cert::generate_self_signed().unwrap();
    let b = localsend::crypto::cert::generate_self_signed().unwrap();
    let (events, mut inbox) = mpsc::channel(16);
    let (stop, stopped) = oneshot::channel();
    let server = start_with_port(
        0,
        Some(TlsConfig {
            cert: b.certificate_pem,
            private_key: b.private_key_pem,
        }),
        ClientInfo {
            alias: "tablet".into(),
            version: "2.2".into(),
            device_model: None,
            device_type: None,
            token: b.fingerprint.clone(),
        },
        None,
        Some(ServerConfigV2 {
            pin: None,
            verify_checksums: true,
            event_tx: events,
        }),
        WebConfig::default(),
        stopped,
    )
    .await
    .unwrap();
    let service = server.usb.as_ref().unwrap().clone();
    let pc = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let android = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = pc.local_addr().unwrap().port();
    let (tx_a, mut rx_b) = mpsc::channel(8);
    let (tx_b, mut rx_a) = mpsc::channel(8);
    let peer = service.clone();
    tokio::spawn(async move { run(pc, true, &mut rx_a, tx_a, peer).await });
    tokio::spawn(async move { run(android, false, &mut rx_b, tx_b, service).await });
    let data = Bytes::from(
        (0..16 * 1024 * 1024 + 109)
            .map(|n| (n ^ (n >> 16)) as u8)
            .collect::<Vec<_>>(),
    );
    let expected = localsend::crypto::hash::sha256_hex(&data);
    let verify = tokio::spawn(async move {
        let ServerEventV2::PrepareUpload {
            files, decision_tx, ..
        } = inbox.recv().await.unwrap()
        else {
            panic!("prepare")
        };
        decision_tx
            .send(PrepareUploadDecisionV2::Accept(
                files.keys().cloned().collect(),
            ))
            .unwrap();
        let ServerEventV2::FileUpload { target_tx, .. } = inbox.recv().await.unwrap() else {
            panic!("upload")
        };
        let (binary_tx, mut parts) = mpsc::channel(3);
        let (result, result_rx) = oneshot::channel();
        assert!(
            target_tx
                .send(FileUploadTarget::Stream {
                    binary_tx,
                    result_rx
                })
                .is_ok()
        );
        let mut actual = vec![];
        while let Some(bytes) = parts.recv().await {
            actual.extend_from_slice(&bytes);
        }
        assert_eq!(localsend::crypto::hash::sha256_hex(&actual), expected);
        result.send(Ok(())).unwrap();
    });
    let sender = LsHttpClientV2::try_new(
        &a.private_key_pem,
        &a.certificate_pem,
        Some(b.fingerprint),
        Some(Duration::from_secs(12)),
    )
    .unwrap();
    let info = RegisterDtoV2 {
        alias: "sender".into(),
        version: "2.2".into(),
        device_model: None,
        device_type: None,
        fingerprint: a.fingerprint,
        port: 53317,
        protocol: ProtocolType::Https,
        download: false,
    };
    let dto = FileDto {
        id: "usb".into(),
        file_name: "test.bin".into(),
        size: data.len() as u64,
        file_type: "application/octet-stream".into(),
        sha256: Some(localsend::crypto::hash::sha256_hex(&data)),
        preview: None,
        metadata: None,
    };
    let prepared = sender
        .prepare_upload(
            ProtocolType::Https,
            "127.0.0.1",
            port,
            None,
            PrepareUploadRequestDtoV2 {
                info,
                files: [("usb".into(), dto)].into(),
            },
            None,
            CancellationToken::new(),
        )
        .await
        .unwrap()
        .response
        .unwrap();
    assert!(prepared.files["usb"].starts_with("lsu1."));
    let (tx, rx) = mpsc::channel(1);
    tx.send(data).await.unwrap();
    drop(tx);
    tokio::time::timeout(
        Duration::from_secs(20),
        LsHttpClient::V2(sender).upload(
            ProtocolType::Https,
            "127.0.0.1",
            port,
            None,
            &prepared.session_id,
            "usb",
            &prepared.files["usb"],
            FileContent::Stream(rx),
            |_| {},
            CancellationToken::new(),
        ),
    )
    .await
    .unwrap()
    .unwrap();
    verify.await.unwrap();
    stop.send(()).unwrap();
}

#[cfg(target_os = "android")]
#[test]
fn detach_releases_busy_accessory_without_waiting_for_the_peer() {
    use std::os::{fd::IntoRawFd, unix::net::UnixStream};
    use std::sync::mpsc as sync;
    use std::time::Duration;

    let (local, _silent_peer) = UnixStream::pair().unwrap();
    let port = std::sync::Arc::new(super::io::open(local.into_raw_fd(), 0).unwrap());
    let (done, exits) = sync::channel();
    let reader = port.clone();
    let read_done = done.clone();
    let read = std::thread::spawn(move || {
        assert!(reader.read(&mut [0; 16]) < 0);
        read_done.send(()).unwrap();
    });
    let writer = port.clone();
    let write = std::thread::spawn(move || {
        while writer.write(&[1; 16384]) {}
        done.send(()).unwrap();
    });
    assert!(matches!(
        exits.recv_timeout(Duration::from_millis(100)),
        Err(sync::RecvTimeoutError::Timeout)
    ));
    port.abort();
    for _ in 0..2 {
        exits.recv_timeout(Duration::from_secs(1)).unwrap();
    }
    read.join().unwrap();
    write.join().unwrap();
    port.abort();
    assert!(port.read(&mut [0; 1]) < 0);
    assert!(!port.write(&[0]));
}

#[cfg(windows)]
#[test]
#[ignore = "requires an idle Android test device already in accessory mode"]
fn cancel_queued_reads_and_reopen() {
    // Never request a mode switch or send bytes. An idle peer may still ping.
    for _ in 0..3 {
        let port = Arc::new(io::open(-1, 0).expect("idle AOA device"));
        let reader = port.clone();
        let (done, exited) = std::sync::mpsc::channel();
        let worker = std::thread::spawn(move || {
            let mut buf = [0; 16384];
            while reader.read(&mut buf) >= 0 {}
            done.send(()).unwrap();
        });
        assert!(matches!(
            exited.recv_timeout(Duration::from_millis(100)),
            Err(std::sync::mpsc::RecvTimeoutError::Timeout)
        ));
        port.abort();
        exited.recv_timeout(Duration::from_secs(2)).unwrap();
        worker.join().unwrap();
        port.abort();
        assert!(port.read(&mut [0; 16384]) < 0);
    }
}
