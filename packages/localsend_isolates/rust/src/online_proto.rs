//! Host-testable wire protocol helpers for Android Airhandup v10 signaling and Offer validation.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};

use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};

pub const SIGNAL_VERSION: u16 = 10;
pub const ROLE_OBSERVE: u8 = 2;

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
    pub fn canonical(a: SocketAddr) -> SocketAddr {
        SocketAddr::new(a.ip().to_canonical(), a.port())
    }

    pub fn usable_ip(ip: IpAddr) -> bool {
        match ip {
            IpAddr::V4(ip) => !(ip.is_unspecified() || ip.is_multicast() || ip.is_broadcast()),
            IpAddr::V6(ip) => {
                !(ip.is_unspecified() || ip.is_multicast() || ip.is_unicast_link_local())
            }
        }
    }

    pub fn public_endpoint(addr: SocketAddr) -> bool {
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

/// Encodes `ClientHello { version: 10, role: Role::Observe(2), name: "", os: "" }`
/// matching `minicbor` `#[derive(Encode)]` array encoding: `[10, 2, "", ""]`,
/// prefixed with `u32 LE` frame length.
pub fn encode_observe_hello() -> Vec<u8> {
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
pub fn decode_cbor_sockaddr(buf: &[u8], pos: &mut usize) -> Result<SocketAddr> {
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
pub fn decode_server_hello(payload: &[u8]) -> Result<(u16, Option<SocketAddr>)> {
    let mut pos = 0;
    let (major, len) = read_cbor_head(payload, &mut pos)?;
    ensure!(major == 4 && len >= 1, "expected ServerHello array");
    let (vm, vv) = read_cbor_head(payload, &mut pos)?;
    ensure!(vm == 0, "expected version uint");
    let version = u16::try_from(vv)?;
    if len >= 2 {
        skip_cbor(payload, &mut pos)?;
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
            (10, Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::new(203, 0, 113, 9)), 50000)))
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
        assert!(
            decode_server_hello(&[0x83, 0x0a, 0xf6, 0x82, 0x02, 0x82, 0x44, 1, 2, 3, 4, 0])
                .is_err()
        );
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
