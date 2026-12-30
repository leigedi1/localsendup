//! LocalSendUp USB transport. The remote adapter can only address the running
//! mutual-TLS LocalSend service. It cannot choose a hostname or port.
mod io;
use bytes::{Buf, Bytes, BytesMut};
use localsend::http::server::UsbService;
use std::collections::HashMap;
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicI32, Ordering},
};
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::mpsc;
use tokio_util::sync::CancellationToken;

static SERVICE: Mutex<Option<UsbService>> = Mutex::new(None);
static LINK: Mutex<Option<(Arc<AtomicI32>, CancellationToken)>> = Mutex::new(None);
pub fn set_service(service: Option<UsbService>) {
    *SERVICE.lock().unwrap() = service;
    lsu_aoa_stop();
}

#[unsafe(no_mangle)]
pub extern "C" fn lsu_aoa_stop() {
    if let Some((_, stop)) = LINK.lock().unwrap().take() {
        stop.cancel();
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn lsu_aoa_candidate() -> i64 {
    io::key()
}
#[unsafe(no_mangle)]
pub extern "C" fn lsu_aoa_poll(fd: i32, approved: i64) -> i32 {
    #[cfg(target_os = "android")]
    let opened = io::open(fd, approved); // consume even if a duplicate arrives
    let mut link = LINK.lock().unwrap();
    #[cfg(target_os = "android")]
    if fd >= 0 {
        if let Some((_, old_stop)) = link.take() {
            old_stop.cancel();
        }
    }
    if let Some((port, stop)) = link.as_ref() {
        if !stop.is_cancelled() {
            return port.load(Ordering::Acquire);
        }
    }
    let Some(service) = SERVICE.lock().unwrap().clone() else {
        return -7;
    };
    #[cfg(windows)]
    let opened = io::open(fd, approved);
    let device = match opened {
        Ok(d) => Arc::new(d),
        Err(e) => return e,
    };
    let port = Arc::new(AtomicI32::new(-4));
    let stop = CancellationToken::new();
    *link = Some((port.clone(), stop.clone()));
    std::thread::spawn(move || {
        #[cfg(windows)]
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build();
        #[cfg(target_os = "android")]
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build();
        if let Ok(rt) = rt {
            rt.block_on(async {
                let Ok(listener) = TcpListener::bind(("127.0.0.1", 0)).await else {
                    return;
                };
                let Ok(addr) = listener.local_addr() else {
                    return;
                };
                let (raw_tx, mut raw_rx) = mpsc::channel::<Bytes>(128);
                let (wire_tx, mut wire_rx) = mpsc::channel::<Bytes>(128);
                let reader = device.clone();
                let cancel = stop.clone();
                std::thread::spawn(move || {
                    let mut buf = vec![0; 16384];
                    while !cancel.is_cancelled() {
                        let n = reader.read(&mut buf);
                        if n < 0
                            || (n > 0
                                && raw_tx
                                    .blocking_send(Bytes::copy_from_slice(&buf[..n as usize]))
                                    .is_err())
                        {
                            break;
                        }
                    }
                    cancel.cancel();
                });
                let writer = device.clone();
                let cancel = stop.clone();
                std::thread::spawn(move || {
                    while let Some(b) = wire_rx.blocking_recv() {
                        if cancel.is_cancelled() || !writer.write(&b) {
                            break;
                        }
                    }
                    cancel.cancel();
                });
                port.store(addr.port() as i32, Ordering::Release);
                tokio::select! {
                    _=stop.cancelled()=>{},
                    _=service.stopped()=>{},
                    _=run(listener,cfg!(windows),&mut raw_rx,wire_tx,service.clone())=>{}
                }
                device.abort();
            });
        }
        stop.cancel();
    });
    -4
}

const OPEN: u8 = 1;
const DATA: u8 = 2;
const CLOSE: u8 = 3;
const PING: u8 = 4;
const MAX_DATA: usize = 16384 - 10;
const HEADER: usize = 9;
const MAX_CHANNELS: usize = 32;
fn begin_frame(op: u8, id: u32, capacity: usize) -> BytesMut {
    let mut b = BytesMut::with_capacity(HEADER + capacity + 1);
    b.extend_from_slice(&[b'L', 1, op]);
    b.extend_from_slice(&id.to_le_bytes());
    b.extend_from_slice(&[0, 0]);
    b
}
fn finish_frame(mut b: BytesMut) -> Bytes {
    let n = (b.len() - HEADER) as u16;
    b[7..9].copy_from_slice(&n.to_le_bytes());
    // A short bulk packet terminates the host read without a separate ZLP.
    if b.len().is_multiple_of(64) {
        b.extend_from_slice(&[0]);
    }
    b.freeze()
}
fn frame(op: u8, id: u32, data: &[u8]) -> Bytes {
    let mut b = begin_frame(op, id, data.len());
    b.extend_from_slice(data);
    finish_frame(b)
}
fn decode(buf: &mut BytesMut) -> Result<Option<(u8, u32, Bytes)>, ()> {
    if buf.len() < HEADER {
        return Ok(None);
    }
    let op = buf[2];
    let id = u32::from_le_bytes(buf[3..7].try_into().unwrap());
    let n = u16::from_le_bytes(buf[7..9].try_into().unwrap()) as usize;
    if buf[..2] != [b'L', 1]
        || !(OPEN..=PING).contains(&op)
        || n > MAX_DATA
        || (op == DATA) != (n != 0)
        || (op == PING) != (id == 0)
    {
        return Err(());
    }
    let pad = (HEADER + n).is_multiple_of(64) as usize;
    if buf.len() < HEADER + n + pad {
        return Ok(None);
    }
    buf.advance(HEADER);
    let data = buf.split_to(n).freeze();
    buf.advance(pad);
    Ok(Some((op, id, data)))
}
type Streams = HashMap<u32, mpsc::Sender<Bytes>>;
fn attach<S: AsyncRead + AsyncWrite + Unpin + Send + 'static>(
    socket: S,
    id: u32,
    streams: &mut Streams,
    wire: &mpsc::Sender<Bytes>,
    ended: &mpsc::Sender<u32>,
) {
    let (tx, mut rx) = mpsc::channel::<Bytes>(128);
    streams.insert(id, tx);
    let wire = wire.clone();
    let ended = ended.clone();
    tokio::spawn(async move {
        let (mut reader, mut writer) = tokio::io::split(socket);
        let upstream = async {
            loop {
                // Read directly into the outbound frame. Keep the short USB
                // packet terminator even when a read lands on a packet boundary.
                let mut b = begin_frame(DATA, id, MAX_DATA);
                let Ok(n) = (&mut reader).take(MAX_DATA as u64).read_buf(&mut b).await else {
                    break;
                };
                if n == 0 {
                    break;
                }
                if wire.send(finish_frame(b)).await.is_err() {
                    break;
                }
            }
        };
        let downstream = async {
            while let Some(data) = rx.recv().await {
                if writer.write_all(&data).await.is_err() {
                    break;
                }
            }
            let _ = writer.shutdown().await;
        };
        tokio::select! {_=upstream=>{},_=downstream=>{}}
        let _ = ended.send(id).await;
    });
}
async fn run(
    listener: TcpListener,
    host: bool,
    input: &mut mpsc::Receiver<Bytes>,
    wire: mpsc::Sender<Bytes>,
    service: UsbService,
) {
    let mut streams = Streams::new();
    let mut next = if host { 1u32 } else { 2 };
    let mut latest = 0;
    let (ended, mut closed) = mpsc::channel(MAX_CHANNELS);
    let mut buf = BytesMut::new();
    let mut tick = tokio::time::interval(Duration::from_secs(3));
    let mut last = std::time::Instant::now();
    // AOA product IDs are shared by unrelated apps. The Android endpoint
    // authenticates the accessory metadata first and initiates our framing.
    // Do not send discovery traffic to an unrelated accessory.
    let mut ready = !host;
    if !host && wire.send(frame(PING, 0, &[])).await.is_err() {
        return;
    }
    loop {
        tokio::select! {
            _=tick.tick()=>{
                if last.elapsed()>Duration::from_secs(35)||(ready&&wire.send(frame(PING,0,&[])).await.is_err()){return;}
            }
            Ok((socket,_))=listener.accept(), if ready && streams.len() < MAX_CHANNELS=>{
                let _=socket.set_nodelay(true);
                let id=next;
                let Some(n)=next.checked_add(2) else{return;};
                next=n;
                if wire.send(frame(OPEN,id,&[])).await.is_err(){return;}
                attach(socket,id,&mut streams,&wire,&ended);
            }
            Some(id)=closed.recv()=>{
                if streams.remove(&id).is_some()&&wire.send(frame(CLOSE,id,&[])).await.is_err(){return;}
            }
            packet=input.recv()=>{
                let Some(packet)=packet else{return;};
                if buf.is_empty() {
                    buf = BytesMut::from(packet);
                } else {
                    buf.extend_from_slice(&packet);
                }
                loop{
                    let (op,id,data)=match decode(&mut buf){Ok(Some(v))=>v,Ok(None)=>break,Err(())=>return};
                    last=std::time::Instant::now();
                    if !ready {
                        if op!=PING{return;}
                        ready=true;
                    }
                    match op{
                        OPEN=>{
                            if id<=latest||(id%2==1)==host{return;}
                            latest=id;
                            if streams.len()>=MAX_CHANNELS{
                                if wire.send(frame(CLOSE,id,&[])).await.is_err(){return;}
                                continue;
                            }
                            let (a,b)=tokio::io::duplex(512*1024);
                            let server=service.clone();
                            tokio::spawn(async move{server.serve(a).await;});
                            attach(b,id,&mut streams,&wire,&ended);
                        }
                        DATA=>{
                            if let Some(tx)=streams.get(&id){
                                if tokio::time::timeout(Duration::from_secs(45),tx.send(data)).await.is_err(){
                                    streams.remove(&id);
                                    let _ = wire.send(frame(CLOSE,id,&[])).await;
                                }
                            }
                        }
                        CLOSE=>{streams.remove(&id);}
                        PING=>{}
                        _=>return
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests;
