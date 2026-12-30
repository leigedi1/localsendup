//! Standalone Android Airhandup v10 relay observation + direct QUIC P2P tunnel.
//!
//! Wire-compatible with `airhand-link::direct::localsendup` and `airhand-proto` v10:
//! - Relay ALPN: `airhand/1`, `SIGNAL_VERSION = 10`, `Role::Observe = 2`
//! - Direct ALPN: `airhand-direct/1`, ephemeral self-signed TLS 1.3 cert, mutual TLS pinned to peer cert
//! - Punch packet: `[0, b'a', b'h', b'p']`
//! - Each QUIC bidirectional stream forwards raw bytes to/from local `127.0.0.1:<local_port>` HTTPS server.

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString, c_char};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, LazyLock, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, anyhow, bail, ensure};
use quinn::crypto::rustls::{QuicClientConfig, QuicServerConfig};
use quinn::udp::Transmit;
use quinn::{ClientConfig, Connection, Endpoint, EndpointConfig, ServerConfig, TransportConfig};
use rustls::DigitallySignedStruct;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::CryptoProvider;
use rustls::pki_types::{CertificateDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::server::danger::{ClientCertVerified, ClientCertVerifier};
use rustls::{DistinguishedName, SignatureScheme};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::net::{TcpListener, TcpStream};
use tokio::task::JoinSet;
use tokio::time::{sleep, timeout};
use tokio_util::sync::CancellationToken;

const ALPN_SIGNAL: &[u8] = b"airhand/1";
const ALPN_DIRECT: &[u8] = b"airhand-direct/1";
const SIGNAL_VERSION: u16 = 10;
const ROLE_OBSERVE: u8 = 2;
const SERVER_NAME: &str = "airhand";
const PUNCH_BYTES: [u8; 4] = [0, b'a', b'h', b'p'];
const MAX_SIGNAL_MSG: usize = 64 * 1024;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Offer {
    pub cert: [u8; 32],
    pub addr: SocketAddr,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub alternate: Option<SocketAddr>,
    pub name: String,
    pub fingerprint: String,
}

impl Offer {
    fn canonical(a: SocketAddr) -> SocketAddr {
        SocketAddr::new(a.ip().to_canonical(), a.port())
    }

    fn usable_ip(ip: IpAddr) -> bool {
        match ip {
            IpAddr::V4(ip) => !(ip.is_unspecified() || ip.is_multicast() || ip.is_broadcast()),
            IpAddr::V6(ip) => {
                !(ip.is_unspecified() || ip.is_multicast() || ip.is_unicast_link_local())
            }
        }
    }

    fn public_endpoint(addr: SocketAddr) -> bool {
        if Self::canonical(addr) != addr {
            return false;
        }
        let ip = addr.ip();
        let public = match ip {
            IpAddr::V4(v) => {
                let [a, b, _, _] = v.octets();
                !v.is_private()
                    && !v.is_link_local()
                    && !v.is_documentation()
                    && a != 0
                    && a < 224
                    && !(a == 100 && (64..=127).contains(&b))
                    && !(a == 198 && (18..=19).contains(&b))
            }
            IpAddr::V6(v) => {
                v.segments()[0] & 0xe000 == 0x2000 && v.segments()[..2] != [0x2001, 0xdb8]
            }
        };
        Self::usable_ip(ip) && !ip.is_loopback() && public && addr.port() >= 1024
    }

    pub fn valid(&self) -> bool {
        Self::public_endpoint(self.addr)
            && self
                .alternate
                .is_none_or(|a| a.is_ipv4() != self.addr.is_ipv4() && Self::public_endpoint(a))
            && !self.name.trim().is_empty()
            && self.name.chars().count() <= 64
            && !self.name.chars().any(char::is_control)
            && self.fingerprint.len() == 64
            && self
                .fingerprint
                .bytes()
                .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_lowercase())
    }
}

#[derive(Debug, Clone, Deserialize)]
struct StartConfig {
    hub: String,
    pin: String,
    name: String,
    fingerprint: String,
    port: u16,
}

#[derive(Debug, Clone, Serialize)]
struct PeerRow {
    name: String,
    fingerprint: String,
    state: &'static str,
    port: u16,
}

#[derive(Debug, Clone, Default)]
struct SharedState {
    session_id: u64,
    running: bool,
    state: &'static str,
    offer: Option<Offer>,
    peers: Vec<Offer>,
    rows: Vec<PeerRow>,
    own_fingerprint: String,
    error: String,
}

static STATE: LazyLock<Mutex<SharedState>> = LazyLock::new(|| {
    Mutex::new(SharedState {
        state: "idle",
        ..Default::default()
    })
});
static STOP: Mutex<Option<CancellationToken>> = Mutex::new(None);

fn parse_fingerprint(s: &str) -> Result<Option<[u8; 32]>> {
    if let Some(c) = s
        .chars()
        .find(|c| !c.is_ascii_hexdigit() && *c != ':' && !c.is_ascii_whitespace())
    {
        bail!("invalid char {c:?} in pin");
    }
    let hex: Vec<u8> = s.bytes().filter(u8::is_ascii_hexdigit).collect();
    if hex.is_empty() {
        return Ok(None);
    }
    ensure!(hex.len() == 64, "pin must be 64 hex digits");
    let mut out = [0u8; 32];
    for (b, pair) in out.iter_mut().zip(hex.chunks(2)) {
        *b = u8::from_str_radix(std::str::from_utf8(pair)?, 16)?;
    }
    Ok(Some(out))
}

fn cert_fingerprint(der: &[u8]) -> [u8; 32] {
    Sha256::digest(der).into()
}

fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

// ───────────────────────────── Minimal CBOR for v10 ClientHello/ServerHello ─────────────────────────────

/// Encodes `ClientHello { version: 10, role: Role::Observe(2), name: "", os: "" }`
/// matching `minicbor` `#[derive(Encode)]` array encoding: `[10, 2, "", ""]`,
/// prefixed with `u32 LE` frame length.
fn encode_observe_hello() -> Vec<u8> {
    let payload: [u8; 5] = [
        0x84, // array(4)
        SIGNAL_VERSION as u8,
        ROLE_OBSERVE,
        0x60, // text(0) ""
        0x60, // text(0) ""
    ];
    let mut out = Vec::with_capacity(4 + payload.len());
    out.extend_from_slice(&(payload.len() as u32).to_le_bytes());
    out.extend_from_slice(&payload);
    out
}

fn read_cbor_head(buf: &[u8], pos: &mut usize) -> Result<(u8, u64)> {
    let b = *buf.get(*pos).context("cbor eof")?;
    *pos += 1;
    let major = b >> 5;
    let ai = b & 0x1f;
    let val = match ai {
        0..=23 => ai as u64,
        24 => {
            let v = *buf.get(*pos).context("cbor u8 eof")? as u64;
            *pos += 1;
            v
        }
        25 => {
            let s = buf.get(*pos..*pos + 2).context("cbor u16 eof")?;
            *pos += 2;
            u16::from_be_bytes([s[0], s[1]]) as u64
        }
        26 => {
            let s = buf.get(*pos..*pos + 4).context("cbor u32 eof")?;
            *pos += 4;
            u32::from_be_bytes([s[0], s[1], s[2], s[3]]) as u64
        }
        27 => {
            let s = buf.get(*pos..*pos + 8).context("cbor u64 eof")?;
            *pos += 8;
            u64::from_be_bytes(s.try_into().unwrap())
        }
        _ => bail!("unsupported cbor ai {ai}"),
    };
    Ok((major, val))
}

fn skip_cbor(buf: &[u8], pos: &mut usize) -> Result<()> {
    let (major, val) = read_cbor_head(buf, pos)?;
    match major {
        0 | 1 | 7 => Ok(()),
        2 | 3 => {
            let len = usize::try_from(val)?;
            ensure!(*pos + len <= buf.len(), "cbor slice overflow");
            *pos += len;
            Ok(())
        }
        4 => {
            for _ in 0..val {
                skip_cbor(buf, pos)?;
            }
            Ok(())
        }
        5 => {
            for _ in 0..val {
                skip_cbor(buf, pos)?;
                skip_cbor(buf, pos)?;
            }
            Ok(())
        }
        6 => skip_cbor(buf, pos),
        _ => bail!("invalid cbor major {major}"),
    }
}

/// Decodes `std::net::SocketAddr` from minicbor 2.3.1's standard encoding:
/// `array(2) [ variant(0=V4 | 1=V6), array(2) [ bytes(4 | 16), port(u16) ] ]`.
pub(crate) fn decode_cbor_sockaddr(buf: &[u8], pos: &mut usize) -> Result<SocketAddr> {
    let (major, len) = read_cbor_head(buf, pos)?;
    ensure!(major == 4 && len == 2, "expected SocketAddr enum array(2)");
    let (tm, tv) = read_cbor_head(buf, pos)?;
    ensure!(tm == 0 && (tv == 0 || tv == 1), "expected SocketAddr variant 0/1");
    let (im, ilen) = read_cbor_head(buf, pos)?;
    ensure!(im == 4 && ilen == 2, "expected SocketAddr inner array(2)");
    let (bm, blen) = read_cbor_head(buf, pos)?;
    ensure!(bm == 2, "expected ip byte string");
    let ip: IpAddr = if tv == 0 && blen == 4 {
        let s = buf.get(*pos..*pos + 4).context("ipv4 eof")?;
        *pos += 4;
        IpAddr::V4(Ipv4Addr::new(s[0], s[1], s[2], s[3]))
    } else if tv == 1 && blen == 16 {
        let s = buf.get(*pos..*pos + 16).context("ipv6 eof")?;
        *pos += 16;
        IpAddr::V6(Ipv6Addr::from(<[u8; 16]>::try_from(s).unwrap()))
    } else {
        bail!("unexpected ip variant/length {tv}/{blen}");
    };
    let (pm, pv) = read_cbor_head(buf, pos)?;
    ensure!(pm == 0 && pv <= u16::MAX as u64, "invalid port");
    Ok(SocketAddr::new(ip, pv as u16))
}

/// Decodes `ServerHello { version, file_limit, observed }`.
fn decode_server_hello(payload: &[u8]) -> Result<(u16, Option<SocketAddr>)> {
    let mut pos = 0;
    let (major, len) = read_cbor_head(payload, &mut pos)?;
    ensure!(major == 4 && len >= 1, "expected ServerHello array");
    let (vm, vv) = read_cbor_head(payload, &mut pos)?;
    ensure!(vm == 0, "expected version uint");
    let version = u16::try_from(vv)?;
    if len >= 2 {
        skip_cbor(payload, &mut pos)?; // file_limit
    }
    let observed = if len >= 3 {
        if payload.get(pos) == Some(&0xf6) {
            None
        } else {
            Some(decode_cbor_sockaddr(payload, &mut pos)?)
        }
    } else {
        None
    };
    Ok((version, observed))
}

// ───────────────────────────── TLS & QUIC Config ─────────────────────────────

struct Cert {
    der: CertificateDer<'static>,
    key: PrivatePkcs8KeyDer<'static>,
    fingerprint: [u8; 32],
}

impl Cert {
    fn generate() -> Result<Self> {
        let ck = rcgen::generate_simple_self_signed(vec![SERVER_NAME.to_string()])
            .map_err(|e| anyhow!("cert gen failed: {e}"))?;
        let der = ck.cert.der().clone();
        Ok(Self {
            fingerprint: cert_fingerprint(&der),
            der,
            key: PrivatePkcs8KeyDer::from(ck.signing_key.serialize_der()),
        })
    }
}

#[derive(Debug)]
struct PinnedVerifier {
    provider: Arc<CryptoProvider>,
    pin: Option<[u8; 32]>,
    mismatch: Arc<AtomicBool>,
    seen: Arc<Mutex<Option<[u8; 32]>>>,
}

impl ServerCertVerifier for PinnedVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        let got = cert_fingerprint(end_entity);
        *self.seen.lock().unwrap() = Some(got);
        match self.pin {
            None => Ok(ServerCertVerified::assertion()),
            Some(pin) if got == pin => Ok(ServerCertVerified::assertion()),
            Some(_) => {
                self.mismatch.store(true, Ordering::Relaxed);
                Err(rustls::Error::General("cert pin mismatch".into()))
            }
        }
    }
    fn verify_tls12_signature(
        &self,
        m: &[u8],
        c: &CertificateDer<'_>,
        d: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            m,
            c,
            d,
            &self.provider.signature_verification_algorithms,
        )
    }
    fn verify_tls13_signature(
        &self,
        m: &[u8],
        c: &CertificateDer<'_>,
        d: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            m,
            c,
            d,
            &self.provider.signature_verification_algorithms,
        )
    }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

#[derive(Debug)]
struct AnyClientVerifier(Arc<CryptoProvider>);

impl ClientCertVerifier for AnyClientVerifier {
    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }
    fn verify_client_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: UnixTime,
    ) -> std::result::Result<ClientCertVerified, rustls::Error> {
        Ok(ClientCertVerified::assertion())
    }
    fn verify_tls12_signature(
        &self,
        _: &[u8],
        _: &CertificateDer<'_>,
        _: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        Err(rustls::Error::General("tls 1.2 disabled".into()))
    }
    fn verify_tls13_signature(
        &self,
        m: &[u8],
        c: &CertificateDer<'_>,
        d: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            m,
            c,
            d,
            &self.0.signature_verification_algorithms,
        )
    }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.0
            .signature_verification_algorithms
            .supported_schemes()
    }
}

fn direct_transport() -> Arc<TransportConfig> {
    let mut t = TransportConfig::default();
    t.max_concurrent_bidi_streams(16u32.into());
    t.max_concurrent_uni_streams(0u32.into());
    t.max_idle_timeout(Some(Duration::from_secs(10).try_into().unwrap()));
    t.keep_alive_interval(Some(Duration::from_secs(3)));
    t.initial_rtt(Duration::from_millis(100));
    t.stream_receive_window((4 * 1024 * 1024u32).into());
    t.receive_window((16 * 1024 * 1024u32).into());
    t.send_window(16 * 1024 * 1024);
    t.datagram_receive_buffer_size(None);
    t.datagram_send_buffer_size(0);
    Arc::new(t)
}

fn signal_client_config(
    pin: Option<[u8; 32]>,
) -> Result<(ClientConfig, Arc<AtomicBool>, Arc<Mutex<Option<[u8; 32]>>>)> {
    let prov = provider();
    let mismatch = Arc::new(AtomicBool::new(false));
    let seen = Arc::new(Mutex::new(None));
    let mut tls = rustls::ClientConfig::builder_with_provider(prov.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedVerifier {
            provider: prov,
            pin,
            mismatch: mismatch.clone(),
            seen: seen.clone(),
        }))
        .with_no_client_auth();
    tls.alpn_protocols = vec![ALPN_SIGNAL.to_vec()];
    let mut cfg = ClientConfig::new(Arc::new(QuicClientConfig::try_from(tls)?));
    let mut t = TransportConfig::default();
    t.max_idle_timeout(Some(Duration::from_secs(10).try_into().unwrap()));
    t.keep_alive_interval(Some(Duration::from_secs(2)));
    cfg.transport_config(Arc::new(t));
    Ok((cfg, mismatch, seen))
}

fn direct_server_config(cert: &Cert) -> Result<ServerConfig> {
    let prov = provider();
    let mut tls = rustls::ServerConfig::builder_with_provider(prov.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .with_client_cert_verifier(Arc::new(AnyClientVerifier(prov)))
        .with_single_cert(vec![cert.der.clone()], cert.key.clone_key().into())?;
    tls.alpn_protocols = vec![ALPN_DIRECT.to_vec()];
    tls.max_early_data_size = 0;
    let mut cfg = ServerConfig::with_crypto(Arc::new(QuicServerConfig::try_from(tls)?));
    cfg.transport_config(direct_transport());
    Ok(cfg)
}

fn direct_client_config(cert: &Cert, peer_fp: [u8; 32]) -> Result<ClientConfig> {
    let prov = provider();
    let mut tls = rustls::ClientConfig::builder_with_provider(prov.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedVerifier {
            provider: prov,
            pin: Some(peer_fp),
            mismatch: Arc::new(AtomicBool::new(false)),
            seen: Arc::new(Mutex::new(None)),
        }))
        .with_client_auth_cert(vec![cert.der.clone()], cert.key.clone_key().into())?;
    tls.alpn_protocols = vec![ALPN_DIRECT.to_vec()];
    let mut cfg = ClientConfig::new(Arc::new(QuicClientConfig::try_from(tls)?));
    cfg.transport_config(direct_transport());
    Ok(cfg)
}

fn peer_identity(conn: &Connection) -> Option<[u8; 32]> {
    let certs = conn
        .peer_identity()?
        .downcast::<Vec<CertificateDer<'static>>>()
        .ok()?;
    certs.first().map(|c| cert_fingerprint(c))
}

fn bind_dual_stack(peer: SocketAddr) -> Result<std::net::UdpSocket> {
    let create = |addr: SocketAddr, dual: bool| -> Result<std::net::UdpSocket> {
        let domain = if addr.is_ipv6() {
            socket2::Domain::IPV6
        } else {
            socket2::Domain::IPV4
        };
        let s = socket2::Socket::new(domain, socket2::Type::DGRAM, Some(socket2::Protocol::UDP))?;
        if dual && addr.is_ipv6() {
            s.set_only_v6(false)?;
        }
        s.set_nonblocking(true)?;
        let _ = s.set_recv_buffer_size(2 * 1024 * 1024);
        let _ = s.set_send_buffer_size(2 * 1024 * 1024);
        s.bind(&addr.into())?;
        Ok(s.into())
    };
    create((Ipv6Addr::UNSPECIFIED, 0).into(), true).or_else(|_| {
        let any: SocketAddr = if peer.is_ipv6() {
            (Ipv6Addr::UNSPECIFIED, 0).into()
        } else {
            (Ipv4Addr::UNSPECIFIED, 0).into()
        };
        create(any, false)
    })
}

fn send_punch(socket: &Arc<dyn quinn::AsyncUdpSocket>, local_v6: bool, to: SocketAddr) {
    let destination = match (to, local_v6) {
        (SocketAddr::V4(v4), true) => {
            SocketAddr::new(v4.ip().to_ipv6_mapped().into(), v4.port())
        }
        _ => to,
    };
    let _ = socket.try_send(&Transmit {
        destination,
        ecn: None,
        contents: &PUNCH_BYTES,
        segment_size: None,
        src_ip: None,
    });
}

async fn observe_once(
    endpoint: &Endpoint,
    cfg: ClientConfig,
    addr: SocketAddr,
    sni: &str,
) -> Result<SocketAddr> {
    let conn = timeout(Duration::from_secs(6), endpoint.connect_with(cfg, addr, sni)?).await??;
    let (mut tx, mut rx) = conn.open_bi().await?;
    tx.write_all(&encode_observe_hello()).await?;
    tx.finish()?;
    let mut len_buf = [0u8; 4];
    timeout(Duration::from_secs(5), rx.read_exact(&mut len_buf)).await??;
    let len = u32::from_le_bytes(len_buf) as usize;
    ensure!(len <= MAX_SIGNAL_MSG, "signal reply too large");
    let mut payload = vec![0u8; len];
    timeout(Duration::from_secs(5), rx.read_exact(&mut payload)).await??;
    let (ver, observed) = decode_server_hello(&payload)?;
    conn.close(0u32.into(), b"observed");
    ensure!(ver == SIGNAL_VERSION, "incompatible relay version {ver}");
    observed
        .map(Offer::canonical)
        .filter(|a| Offer::public_endpoint(*a))
        .context("relay returned no valid public mapping")
}

async fn open_hub(cfg: &StartConfig) -> Result<(Offer, Endpoint, Arc<dyn quinn::AsyncUdpSocket>, bool, Cert)> {
    let host = cfg
        .hub
        .rsplit_once(':')
        .map(|(h, _)| h)
        .unwrap_or(&cfg.hub)
        .trim_matches(['[', ']']);
    let sni = if host.parse::<IpAddr>().is_ok() {
        "airhand".to_string()
    } else {
        host.to_string()
    };
    let addrs: Vec<SocketAddr> = tokio::net::lookup_host(&cfg.hub)
        .await?
        .map(Offer::canonical)
        .collect();
    ensure!(!addrs.is_empty(), "hub resolved to no addresses");
    let pin = parse_fingerprint(&cfg.pin)?;
    let (sig_cfg, mismatch, seen) = signal_client_config(pin)?;
    let runtime = quinn::default_runtime().context("no quinn runtime")?;
    let raw = bind_dual_stack(addrs[0])?;
    let async_sock: Arc<dyn quinn::AsyncUdpSocket> = runtime.wrap_udp_socket(raw)?;
    let local_v6 = async_sock.local_addr().is_ok_and(|a| a.is_ipv6());
    let endpoint = Endpoint::new_with_abstract_socket(
        EndpointConfig::default(),
        None,
        async_sock.clone(),
        runtime,
    )?;

    let mut primary = None;
    for &addr in &addrs {
        match observe_once(&endpoint, sig_cfg.clone(), addr, &sni).await {
            Ok(obs) => {
                primary = Some((addr, obs));
                break;
            }
            Err(_) => {
                if mismatch.load(Ordering::Relaxed) {
                    bail!("relay cert pin mismatch");
                }
            }
        }
    }
    let (used_addr, mut mapped) = primary.context("relay observe failed")?;
    let mut alternate = None;
    if local_v6 {
        let pinned = pin.or_else(|| *seen.lock().unwrap());
        if let Ok((alt_cfg, _, _)) = signal_client_config(pinned) {
            for &addr in addrs.iter().filter(|a| a.is_ipv4() != used_addr.is_ipv4()).take(2) {
                if let Ok(obs) = observe_once(&endpoint, alt_cfg.clone(), addr, &sni).await
                    && obs.is_ipv4() != mapped.is_ipv4()
                {
                    alternate = Some(obs);
                    break;
                }
            }
        }
    }
    if let Some(v4) = alternate.filter(SocketAddr::is_ipv4) {
        alternate = Some(mapped);
        mapped = v4;
    }

    let cert = Cert::generate()?;
    endpoint.set_server_config(Some(direct_server_config(&cert)?));
    let offer = Offer {
        cert: cert.fingerprint,
        addr: mapped,
        alternate,
        name: cfg.name.trim().to_string(),
        fingerprint: cfg.fingerprint.to_ascii_uppercase(),
    };
    ensure!(offer.valid(), "local offer invalid");
    Ok((offer, endpoint, async_sock, local_v6, cert))
}

async fn splice(
    mut tcp: TcpStream,
    (tx, rx): (quinn::SendStream, quinn::RecvStream),
) -> Result<()> {
    let mut quic = tokio::io::join(rx, tx);
    tokio::io::copy_bidirectional_with_sizes(&mut tcp, &mut quic, 64 * 1024, 64 * 1024).await?;
    Ok(())
}

async fn forward(conn: Connection, listener: TcpListener, local_port: u16) -> Result<()> {
    let mut outgoing = JoinSet::<Result<()>>::new();
    let mut incoming = JoinSet::<Result<()>>::new();
    loop {
        tokio::select! {
            item = listener.accept(), if outgoing.len() < 16 => {
                let (tcp, _) = item?;
                let _ = tcp.set_nodelay(true);
                let c = conn.clone();
                outgoing.spawn(async move {
                    splice(tcp, timeout(Duration::from_secs(8), c.open_bi()).await??).await
                });
            }
            item = conn.accept_bi(), if incoming.len() < 16 => {
                let streams = item?;
                incoming.spawn(async move {
                    let target = SocketAddr::from(([127, 0, 0, 1], local_port));
                    let tcp = timeout(Duration::from_secs(3), TcpStream::connect(target)).await??;
                    let _ = tcp.set_nodelay(true);
                    splice(tcp, streams).await
                });
            }
            _ = outgoing.join_next(), if !outgoing.is_empty() => {}
            _ = incoming.join_next(), if !incoming.is_empty() => {}
            _ = conn.closed() => return Ok(()),
        }
    }
}

struct Tunnel {
    conn: Connection,
    port: u16,
    task: tokio::task::JoinHandle<()>,
}
impl Drop for Tunnel {
    fn drop(&mut self) {
        self.conn.close(0u32.into(), b"offline");
        self.task.abort();
    }
}

async fn punch_peer(
    endpoint: Endpoint,
    sock: Arc<dyn quinn::AsyncUdpSocket>,
    local_v6: bool,
    own_cert: &Cert,
    peer: Offer,
) -> Result<Connection> {
    let client_cfg = direct_client_config(own_cert, peer.cert)?;
    let mut candidates = vec![peer.addr];
    if let Some(alt) = peer.alternate {
        candidates.push(alt);
    }
    candidates.retain(|a| a.is_ipv4() || local_v6);
    ensure!(!candidates.is_empty(), "no usable candidate");
    let shots = async {
        for _ in 0..20 {
            for &addr in &candidates {
                send_punch(&sock, local_v6, addr);
            }
            sleep(Duration::from_millis(200)).await;
        }
    };
    let dial = async {
        if own_cert.fingerprint < peer.cert {
            let budget = Duration::from_millis(if candidates.len() > 1 { 1850 } else { 3900 });
            for &addr in &candidates {
                if let Ok(c) = endpoint.connect_with(client_cfg.clone(), addr, SERVER_NAME)
                    && let Ok(Ok(conn)) = timeout(budget, c).await
                    && peer_identity(&conn) == Some(peer.cert)
                {
                    return Ok(conn);
                }
            }
            bail!("direct dial failed");
        }
        std::future::pending().await
    };
    tokio::select! {
        _ = shots => bail!("punch timeout"),
        res = dial => res,
    }
}

async fn run_service(my_id: u64, cfg: StartConfig, stop: CancellationToken) {
    while !stop.is_cancelled() {
        let opened = timeout(Duration::from_secs(12), open_hub(&cfg)).await;
        let (offer, endpoint, sock, local_v6, cert) = match opened {
            Ok(Ok(v)) => v,
            Ok(Err(e)) => {
                let msg = e.to_string();
                let fatal = msg.contains("pin mismatch") || msg.contains("local offer invalid");
                {
                    let mut s = STATE.lock().unwrap();
                    if s.session_id != my_id {
                        return;
                    }
                    s.state = "error";
                    s.offer = None;
                    s.rows.clear();
                    s.error = msg;
                }
                if fatal {
                    return;
                }
                tokio::select! {
                    _ = stop.cancelled() => return,
                    _ = sleep(Duration::from_secs(5)) => continue,
                }
            }
            Err(_) => {
                {
                    let mut s = STATE.lock().unwrap();
                    if s.session_id != my_id {
                        return;
                    }
                    s.state = "error";
                    s.offer = None;
                    s.rows.clear();
                    s.error = "relay timeout".into();
                }
                tokio::select! {
                    _ = stop.cancelled() => return,
                    _ = sleep(Duration::from_secs(5)) => continue,
                }
            }
        };
        {
            let mut s = STATE.lock().unwrap();
            if s.session_id != my_id {
                endpoint.close(0u32.into(), b"offline");
                return;
            }
            s.state = "ready";
            s.offer = Some(offer.clone());
            s.error.clear();
        }

        let (tx, mut rx) = tokio::sync::mpsc::channel::<Connection>(16);
        let mut jobs = JoinSet::new();
        let accept_ep = endpoint.clone();
        let accept_tx = tx.clone();
        let accept_stop = stop.clone();
        jobs.spawn(async move {
            loop {
                tokio::select! {
                    _ = accept_stop.cancelled() => break,
                    incoming = accept_ep.accept() => {
                        let Some(inc) = incoming else { break; };
                        if let Ok(Ok(conn)) = timeout(Duration::from_secs(4), inc).await {
                            if accept_tx.send(conn).await.is_err() {
                                break;
                            }
                        }
                    }
                }
            }
        });

        let mut attempts = HashMap::<[u8; 32], Instant>::new();
        let mut links = HashMap::<[u8; 32], Tunnel>::new();
        let mut idle_since = Instant::now();
        let mut refresh_nat = false;
        loop {
            if stop.is_cancelled() {
                break;
            }
            let peers = {
                let s = STATE.lock().unwrap();
                if s.session_id != my_id {
                    break;
                }
                s.peers.clone()
            };
            let valid = |k: &[u8; 32]| peers.iter().any(|p| p.cert == *k);
            attempts.retain(|k, _| valid(k));
            links.retain(|k, v| valid(k) && v.conn.close_reason().is_none() && !v.task.is_finished());

            while let Ok(conn) = rx.try_recv() {
                let Some(key) = peer_identity(&conn) else {
                    continue;
                };
                if !valid(&key) || links.contains_key(&key) || key == offer.cert {
                    conn.close(0u32.into(), b"unpaired");
                    continue;
                }
                if let Ok(listener) = TcpListener::bind("127.0.0.1:0").await
                    && let Ok(addr) = listener.local_addr()
                {
                    let c = conn.clone();
                    let target_port = cfg.port;
                    let task = tokio::spawn(async move {
                        let _ = forward(c, listener, target_port).await;
                    });
                    links.insert(
                        key,
                        Tunnel {
                            conn,
                            port: addr.port(),
                            task,
                        },
                    );
                }
            }

            if FORCE_REFRESH.swap(false, Ordering::AcqRel) {
                refresh_nat = true;
                break;
            }
            if !links.is_empty() {
                idle_since = Instant::now();
            } else if idle_since.elapsed() > Duration::from_secs(55) {
                refresh_nat = true;
                break;
            }

            let mut rows = Vec::with_capacity(peers.len());
            for p in peers {
                let (state, port) = if let Some(link) = links.get(&p.cert) {
                    ("direct", link.port)
                } else {
                    let elapsed = attempts.get(&p.cert).map(Instant::elapsed);
                    if elapsed.is_none_or(|d| d >= Duration::from_secs(8)) {
                        attempts.insert(p.cert, Instant::now());
                        let ep = endpoint.clone();
                        let s = sock.clone();
                        let c_copy = Cert {
                            der: cert.der.clone(),
                            key: cert.key.clone_key(),
                            fingerprint: cert.fingerprint,
                        };
                        let out = tx.clone();
                        let offer_p = p.clone();
                        jobs.spawn(async move {
                            if let Ok(conn) = punch_peer(ep, s, local_v6, &c_copy, offer_p).await {
                                let _ = out.send(conn).await;
                            }
                        });
                        ("punching", 0)
                    } else if elapsed.unwrap() >= Duration::from_secs(4) {
                        ("failed", 0)
                    } else {
                        ("punching", 0)
                    }
                };
                rows.push(PeerRow {
                    name: p.name,
                    fingerprint: p.fingerprint,
                    state,
                    port,
                });
            }
            {
                let mut s = STATE.lock().unwrap();
                if s.session_id != my_id {
                    break;
                }
                s.rows = rows;
            }
            while jobs.try_join_next().is_some() {}
            tokio::select! {
                _ = stop.cancelled() => break,
                _ = sleep(Duration::from_millis(250)) => {}
            }
        }
        links.clear();
        endpoint.close(0u32.into(), b"offline");
        if refresh_nat && !stop.is_cancelled() {
            let mut s = STATE.lock().unwrap();
            if s.session_id != my_id {
                return;
            }
            s.state = "connecting";
            s.offer = None;
            s.rows.clear();
            continue;
        }
        break;
    }
    let mut s = STATE.lock().unwrap();
    if s.session_id == my_id && s.running {
        s.running = false;
        s.state = "idle";
        s.offer = None;
        s.rows.clear();
        s.peers.clear();
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn lsu_online_start(cfg_json: *const c_char) -> i32 {
    if cfg_json.is_null() {
        return -1;
    }
    let Ok(raw) = unsafe { CStr::from_ptr(cfg_json) }.to_str() else {
        return -1;
    };
    let Ok(cfg) = serde_json::from_str::<StartConfig>(raw) else {
        return -2;
    };
    if cfg.hub.is_empty()
        || cfg.port < 1024
        || cfg.fingerprint.len() != 64
        || cfg.name.trim().is_empty()
        || cfg.name.chars().count() > 64
    {
        return -2;
    }
    lsu_online_stop();
    let stop = CancellationToken::new();
    *STOP.lock().unwrap() = Some(stop.clone());
    let my_id = {
        let mut s = STATE.lock().unwrap();
        s.session_id = s.session_id.wrapping_add(1);
        s.running = true;
        s.state = "connecting";
        s.offer = None;
        s.rows.clear();
        s.peers.clear();
        s.own_fingerprint = cfg.fingerprint.to_ascii_uppercase();
        s.error.clear();
        s.session_id
    };
    std::thread::spawn(move || {
        let Ok(rt) = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
        else {
            let mut s = STATE.lock().unwrap();
            if s.session_id == my_id {
                s.state = "error";
                s.error = "runtime init failed".into();
            }
            return;
        };
        rt.block_on(run_service(my_id, cfg, stop));
    });
    0
}

#[unsafe(no_mangle)]
pub extern "C" fn lsu_online_set_peers(peers_json: *const c_char) -> i32 {
    if peers_json.is_null() {
        return -1;
    }
    let Ok(raw) = unsafe { CStr::from_ptr(peers_json) }.to_str() else {
        return -1;
    };
    let Ok(list) = serde_json::from_str::<Vec<Offer>>(raw) else {
        return -2;
    };
    let mut s = STATE.lock().unwrap();
    let own = s.own_fingerprint.clone();
    let mut seen = HashSet::new();
    s.peers = list
        .into_iter()
        .take(16)
        .filter(|p| p.valid() && p.fingerprint != own && seen.insert(p.cert))
        .collect();
    0
}

#[unsafe(no_mangle)]
pub extern "C" fn lsu_online_snapshot(out_buf: *mut u8, capacity: usize) -> i32 {
    if out_buf.is_null() || capacity == 0 {
        return -1;
    }
    let s = STATE.lock().unwrap();
    let payload = serde_json::json!({
        "state": s.state,
        "offer": s.offer,
        "peers": s.rows,
        "error": s.error,
    });
    drop(s);
    let Ok(bytes) = serde_json::to_vec(&payload) else {
        return -2;
    };
    if bytes.len() > capacity {
        return -3;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_buf, bytes.len());
    }
    bytes.len() as i32
}

static FORCE_REFRESH: AtomicBool = AtomicBool::new(false);

#[unsafe(no_mangle)]
pub extern "C" fn lsu_online_refresh() {
    FORCE_REFRESH.store(true, Ordering::Release);
}

#[unsafe(no_mangle)]
pub extern "C" fn lsu_online_stop() {
    if let Some(stop) = STOP.lock().unwrap().take() {
        stop.cancel();
    }
    let mut s = STATE.lock().unwrap();
    s.session_id = s.session_id.wrapping_add(1);
    s.running = false;
    s.state = "idle";
    s.offer = None;
    s.peers.clear();
    s.rows.clear();
    s.error.clear();
}

#[allow(dead_code)]
fn _keep_cstring(_: CString) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encode_observe_hello_matches_minicbor() {
        assert_eq!(
            encode_observe_hello(),
            vec![5, 0, 0, 0, 0x84, 10, 2, 0x60, 0x60]
        );
    }

    #[test]
    fn decode_server_hello_ipv4_ipv6_and_none() {
        let v4 = [
            0x83, 0x0a, 0xf6, 0x82, 0x00, 0x82, 0x44, 203, 0, 113, 9, 0x19, 0xc3, 0x50,
        ];
        assert_eq!(
            decode_server_hello(&v4).unwrap(),
            (10, Some("203.0.113.9:50000".parse().unwrap()))
        );

        let v6 = [
            0x83, 0x0a, 0x1a, 0x00, 0x10, 0x00, 0x00, 0x82, 0x01, 0x82, 0x50, 0x26, 0x06, 0x47,
            0x00, 0x47, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0x11, 0x11, 0x19, 0xd4, 0x31,
        ];
        assert_eq!(
            decode_server_hello(&v6).unwrap(),
            (10, Some("[2606:4700:4700::1111]:54321".parse().unwrap()))
        );

        assert_eq!(decode_server_hello(&[0x83, 0x0a, 0xf6, 0xf6]).unwrap(), (10, None));
        assert!(decode_server_hello(&[0x83, 0x0a, 0xf6, 0x82, 0x00, 0x82, 0x44, 1, 2]).is_err());
        assert!(decode_server_hello(&[0x83, 0x0a, 0xf6, 0x82, 0x02, 0x82, 0x44, 1, 2, 3, 4, 0]).is_err());
    }

    #[test]
    fn offer_validates_public_endpoints_and_fields() {
        let mut offer = Offer {
            cert: [1; 32],
            addr: SocketAddr::new(IpAddr::V4(Ipv4Addr::new(8, 8, 8, 8)), 40311),
            alternate: Some("[2606:4700:4700::1111]:54321".parse().unwrap()),
            name: "Tablet".into(),
            fingerprint: "A".repeat(64),
        };
        assert!(offer.valid());
        offer.alternate = Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::new(8, 8, 4, 4)), 54321));
        assert!(!offer.valid());
        offer.alternate = None;
        offer.addr = SocketAddr::new(IpAddr::V4(Ipv4Addr::new(192, 168, 1, 5)), 53317);
        assert!(!offer.valid());
        offer.addr = SocketAddr::new(IpAddr::V4(Ipv4Addr::new(8, 8, 8, 8)), 40311);
        offer.fingerprint = "a".repeat(64);
        assert!(!offer.valid());
    }
}
