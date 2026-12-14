//! Minimal socketioxide server: default config, one namespace, counts disconnect reasons.
use std::sync::{
    Arc,
    atomic::{AtomicU64, Ordering},
};

use socketioxide::{SocketIo, extract::SocketRef, socket::DisconnectReason};

#[derive(Default)]
struct Counts {
    connected: AtomicU64,
    multiple_polling: AtomicU64,
    other: AtomicU64,
}

fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .init();

    // WORKERS: tokio worker threads (default: number of CPUs).
    let workers: usize = std::env::var("WORKERS")
        .ok()
        .and_then(|w| w.parse().ok())
        .unwrap_or_else(|| std::thread::available_parallelism().map_or(1, |n| n.get()));
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(workers)
        .enable_all()
        .build()
        .unwrap()
        .block_on(run(workers));
}

async fn run(workers: usize) {
    let counts = Arc::new(Counts::default());
    let (layer, io) = SocketIo::new_layer();

    let c = counts.clone();
    io.ns("/", move |socket: SocketRef| {
        let c = c.clone();
        async move {
            c.connected.fetch_add(1, Ordering::Relaxed);
            let c = c.clone();
            socket.on_disconnect(move |s: SocketRef, reason: DisconnectReason| {
                let c = c.clone();
                async move {
                    if matches!(reason, DisconnectReason::MultipleHttpPollingError) {
                        c.multiple_polling.fetch_add(1, Ordering::Relaxed);
                        eprintln!("MultipleHttpPollingError sid={}", s.id);
                    } else if !matches!(
                        reason,
                        DisconnectReason::ClientNSDisconnect | DisconnectReason::TransportClose
                    ) {
                        c.other.fetch_add(1, Ordering::Relaxed);
                        eprintln!("disconnect sid={} reason={reason:?}", s.id);
                    }
                }
            });
        }
    });

    let app = axum::Router::new().layer(layer);
    let port = std::env::var("PORT").unwrap_or_else(|_| "3000".into());
    let listener = tokio::net::TcpListener::bind(format!("127.0.0.1:{port}"))
        .await
        .unwrap();
    eprintln!("listening on 127.0.0.1:{port} with {workers} worker threads");

    let c = counts.clone();
    axum::serve(listener, app)
        .with_graceful_shutdown(async {
            tokio::signal::ctrl_c().await.ok();
        })
        .await
        .unwrap();
    println!(
        "server: connected={} MultipleHttpPollingError={} other_unexpected={}",
        c.connected.load(Ordering::Relaxed),
        c.multiple_polling.load(Ordering::Relaxed),
        c.other.load(Ordering::Relaxed),
    );
}
