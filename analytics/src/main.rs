use axum::{
    extract::{DefaultBodyLimit, State},
    http::StatusCode as Code,
    routing::{get, post},
    Json, Router,
};
use chrono::{NaiveDate, Utc};
use rusqlite::{params, Connection};
use serde::Deserialize;
use std::{
    env,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Report {
    date: String,
    day: String,
    week: String,
    month: String,
    version: String,
    build: Option<u32>,
    os: u8,
    device: String,
    channel: String,
    first: bool,
    returning: bool,
    automix: bool,
    lyrics: bool,
    addon: Option<bool>,
    wifi: String,
    mobile: String,
    minutes: String,
}
impl Report {
    fn valid(&self, d: NaiveDate) -> bool {
        let quality = |s: &str| matches!(s, "LOW" | "MEDIUM" | "HIGH" | "LOSSLESS" | "unknown");
        self.date == d.to_string()
            && [&self.day, &self.week, &self.month].iter().all(|s| {
                s.len() == 32
                    && s.bytes()
                        .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
            })
            && self.version.split('.').count() == 3
            && self
                .version
                .split('.')
                .all(|n| !n.is_empty() && n.len() <= 3 && n.bytes().all(|x| x.is_ascii_digit()))
            && !matches!(self.build, Some(0 | 1_000_000..))
            && (18..=99).contains(&self.os)
            && matches!(self.device.as_str(), "iPhone" | "iPad")
            && matches!(self.channel.as_str(), "preview" | "stable")
            && quality(&self.wifi)
            && quality(&self.mobile)
            && matches!(
                self.minutes.as_str(),
                "unknown" | "0" | "1-29" | "30-59" | "60-119" | "120+"
            )
    }
}
fn setup(db: &Connection) -> rusqlite::Result<()> {
    db.execute_batch("PRAGMA journal_mode=WAL;
    PRAGMA secure_delete=ON;
    CREATE TABLE IF NOT EXISTS seen(period TEXT, token TEXT, expires TEXT, PRIMARY KEY(period,token)) WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS expiry ON seen(expires);
    CREATE TABLE IF NOT EXISTS totals(day TEXT,version TEXT,channel TEXT,metric TEXT,value TEXT,n INTEGER,
    PRIMARY KEY(day,version,channel,metric,value)) WITHOUT ROWID;")
}
fn save(db: &mut Connection, d: NaiveDate, r: &Report) -> rusqlite::Result<bool> {
    let tx = db.transaction()?;
    let day = d.to_string();
    let week = d.format("%G-W%V").to_string();
    let month = d.format("%Y-%m").to_string();
    let mark = |period: &str, key: &str, days: u64| {
        tx.execute(
            "INSERT OR IGNORE INTO seen VALUES(?,?,?)",
            params![period, key, (d + chrono::Days::new(days)).to_string()],
        )
    };
    if mark(&day, &r.day, 2)? == 0 {
        return Ok(false);
    }
    let count = |metric: &str, value: &str| {
        tx.execute(
            "INSERT INTO totals VALUES(?,?,?,?,?,1)
        ON CONFLICT DO UPDATE SET n=n+1",
            params![day, r.version, r.channel, metric, value],
        )
    };
    count("active", "day")?;
    if let Some(build) = r.build {
        count("build", &build.to_string())?;
    } else {
        count("build", "unknown")?;
    }
    if mark(&week, &r.week, 8)? == 1 {
        count("active", "week")?;
        if r.returning {
            count("returning", "week")?;
        }
    }
    if mark(&month, &r.month, 32)? == 1 {
        count("active", "month")?;
    }
    if r.first {
        count("new", "day")?;
    }
    for (k, v) in [
        ("device", &r.device),
        ("os", &r.os.to_string()),
        ("wifi", &r.wifi),
        ("mobile", &r.mobile),
        ("previousDayMinutes", &r.minutes),
    ] {
        count(k, v)?;
    }
    for (k, v) in [
        ("AutoMix", Some(r.automix)),
        ("Live Lyrics", Some(r.lyrics)),
        ("Addons", r.addon),
    ] {
        count(
            k,
            match v {
                Some(true) => "on",
                Some(false) => "off",
                None => "unknown",
            },
        )?;
    }
    tx.commit()?;
    Ok(true)
}
type Db = Arc<Mutex<Connection>>;
async fn submit(State(db): State<Db>, Json(r): Json<Report>) -> Code {
    let d = Utc::now().date_naive();
    if !r.valid(d) {
        return Code::UNPROCESSABLE_ENTITY;
    }
    match tokio::task::spawn_blocking(move || save(&mut db.lock().unwrap(), d, &r)).await {
        Ok(Ok(_)) => Code::NO_CONTENT,
        _ => {
            eprintln!("aggregate write failed");
            Code::SERVICE_UNAVAILABLE
        }
    }
}
#[tokio::main]
async fn main() {
    let db = Arc::new(Mutex::new(Connection::open("usage.db").unwrap()));
    setup(&db.lock().unwrap()).unwrap();
    let maintenance = db.clone();
    tokio::spawn(async move {
        loop {
            let db = maintenance.clone();
            let _ = tokio::task::spawn_blocking(move || {
                if db
                    .lock()
                    .unwrap()
                    .execute("DELETE FROM seen WHERE expires<=date('now')", [])
                    .is_err()
                {
                    eprintln!("expiry failed");
                }
            })
            .await;
            tokio::time::sleep(Duration::from_secs(900)).await;
        }
    });
    let quota = Arc::new(Mutex::new((Instant::now(), 0usize)));
    let api = Router::new()
        .route("/v1/usage", post(submit))
        .route("/health", get(|| async { "ok" }))
        .layer(DefaultBodyLimit::max(1024))
        .layer(axum::middleware::from_fn(
            move |req: axum::extract::Request, next: axum::middleware::Next| {
                let allowed = {
                    let mut limit = quota.lock().unwrap();
                    if limit.0.elapsed() >= Duration::from_secs(1) {
                        *limit = (Instant::now(), 0);
                    }
                    limit.1 += 1;
                    limit.1 <= 20
                };
                async move {
                    if allowed {
                        Ok(next.run(req).await)
                    } else {
                        Err(Code::TOO_MANY_REQUESTS)
                    }
                }
            },
        ))
        .with_state(db);
    let dir = env::var("CREDENTIALS_DIRECTORY").unwrap();
    let config = axum_server::tls_rustls::RustlsConfig::from_pem_file(
        format!("{dir}/cert"),
        format!("{dir}/key"),
    )
    .await
    .unwrap();
    axum_server::bind_rustls(
        "0.0.0.0:443".parse::<std::net::SocketAddr>().unwrap(),
        config,
    )
    .serve(api.into_make_service())
    .await
    .unwrap();
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn periods_and_privacy() {
        let mut db = Connection::open_in_memory().unwrap();
        setup(&db).unwrap();
        let mut r: Report = serde_json::from_str(include_str!("../example.json")).unwrap();
        let d = NaiveDate::from_ymd_opt(2026, 12, 31).unwrap();
        assert!(r.valid(d));
        assert!(save(&mut db, d, &r).unwrap());
        assert!(r.build.is_none());
        r.build = Some(0);
        assert!(!r.valid(d));
        r.build = Some(1_000_000);
        assert!(!r.valid(d));
        r.build = Some(112);
        assert!(r.valid(d));
        assert!(!save(&mut db, d, &r).unwrap());
        r.day = "e".repeat(32);
        r.first = false;
        let tomorrow = d.succ_opt().unwrap();
        assert!(!r.valid(tomorrow));
        r.date = tomorrow.to_string();
        r.month = "f".repeat(32);
        assert!(save(&mut db, tomorrow, &r).unwrap());
        for (period, n) in [("day", 2), ("week", 1), ("month", 2)] {
            assert_eq!(
                db.query_row(
                    "SELECT sum(n) FROM totals WHERE metric='active' AND value=?",
                    [period],
                    |x| x.get::<_, i32>(0)
                )
                .unwrap(),
                n
            );
        }
        for build in ["unknown", "112"] {
            let n: i32 = db
                .query_row(
                    "SELECT sum(n) FROM totals WHERE metric='build' AND value=?",
                    [build],
                    |row| row.get(0),
                )
                .unwrap();
            assert_eq!(n, 1);
        }
        r.wifi = "unexpected".into();
        assert!(!r.valid(tomorrow));
        let mut value: serde_json::Value =
            serde_json::from_str(include_str!("../example.json")).unwrap();
        value["track"] = "forbidden".into();
        assert!(serde_json::from_value::<Report>(value).is_err());
    }
}
