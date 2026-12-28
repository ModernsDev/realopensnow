use super::*;
use crate::refresh::PointRow;
use serde_json::json;
use std::{
    collections::VecDeque,
    sync::{
        Arc, Mutex,
        atomic::{AtomicI64, AtomicUsize},
    },
};

const AT: i64 = 1_795_836_000_000;
const URL: &str = "https://worker.example/api/internal/tracked";

#[derive(Default)]
struct Rows {
    tracked: Option<Vec<String>>,
    reads: Vec<String>,
    writes: Vec<Value>,
    outcomes: VecDeque<WriteState>,
    version_reads: usize,
    stations: Vec<(String, String, i64)>,
}

#[derive(Default)]
struct Memory {
    rows: Mutex<Rows>,
    observed_version: i64,
    fail_point: Option<String>,
    fail_queue: bool,
}

impl Store for Memory {
    async fn replace_tracked(&self, points: &[String], _at: i64) -> Result<()> {
        self.rows.lock().unwrap().tracked = Some(points.to_vec());
        Ok(())
    }
    async fn queue(&self) -> Result<(bool, Vec<String>)> {
        ensure!(!self.fail_queue, "queue read failed");
        let rows = self.rows.lock().unwrap();
        Ok((
            rows.tracked.is_some(),
            rows.tracked.clone().unwrap_or_default(),
        ))
    }
    async fn load_point(&self, point: &str) -> Result<PointRow> {
        self.rows.lock().unwrap().reads.push(point.into());
        ensure!(
            self.fail_point.as_deref() != Some(point),
            "point read failed"
        );
        Ok(PointRow {
            version: 0,
            config: None,
            state: Value::Null,
            series: Value::Null,
            built_date: None,
            built: false,
        })
    }
    async fn version(&self, _: &str) -> Result<i64> {
        self.rows.lock().unwrap().version_reads += 1;
        Ok(self.observed_version)
    }
    async fn commit(
        &self,
        point: &str,
        c: &Commit,
        slot: Option<i64>,
        at: i64,
    ) -> Result<WriteState> {
        let mut rows = self.rows.lock().unwrap();
        rows.writes.push(json!({"point":point,"version":c.expected_version,"slot":slot,
            "snapshot":c.snapshot,"at":at,"state":c.state,"fetched":c.fetched,"failed":c.failed,"limited":c.limited}));
        Ok(rows.outcomes.pop_front().unwrap_or(WriteState::Committed))
    }
    async fn tracked_forecast(&self, _: &str, _: bool) -> Result<Option<(PointRow, Value)>> {
        unreachable!()
    }
    async fn save_stations(&self, rows: &[(String, String)], at: i64) -> Result<()> {
        let mut saved = self.rows.lock().unwrap();
        saved
            .stations
            .extend(rows.iter().map(|(s, p)| (s.clone(), p.clone(), at)));
        Ok(())
    }
    async fn station(&self, _: &str) -> Result<Option<String>> {
        unreachable!()
    }
}

struct Remote {
    manifest: Value,
    status: u16,
    bad_meta: bool,
    requests: Mutex<Vec<Get>>,
    concurrent_metas: AtomicUsize,
    peak_metas: AtomicUsize,
    advance_clock: Option<Arc<AtomicI64>>,
}

impl Remote {
    fn with_points(points: &[&str]) -> Self {
        Self {
            manifest: json!({"catalog":catalog().digest,"points":points}),
            status: 200,
            bad_meta: false,
            requests: Mutex::default(),
            concurrent_metas: 0.into(),
            peak_metas: 0.into(),
            advance_clock: None,
        }
    }
}

impl Upstream for Remote {
    async fn get(&self, r: Get) -> Result<Reply> {
        let response = match r.kind {
            "tracked" => {
                assert_eq!(r.url, URL);
                assert_eq!(r.bearer.as_deref(), Some("worker-secret"));
                assert_eq!(r.timeout.as_secs(), 10);
                Reply {
                    status: 200,
                    body: serde_json::to_vec(&self.manifest)?,
                }
            }
            "meta" => {
                let active = self.concurrent_metas.fetch_add(1, Ordering::SeqCst) + 1;
                self.peak_metas.fetch_max(active, Ordering::SeqCst);
                tokio::task::yield_now().await;
                self.concurrent_metas.fetch_sub(1, Ordering::SeqCst);
                assert_eq!(r.timeout.as_secs(), 10);
                assert!(r.bearer.is_none());
                let init = if self.bad_meta && r.url.contains("/dwd_icon_eu/") {
                    json!("not an integer")
                } else {
                    json!(AT / 1000 - 21600)
                };
                Reply {
                    status: 200,
                    body: serde_json::to_vec(
                        &json!({"last_run_initialisation_time":init,"last_run_availability_time":AT/1000-1}),
                    )?,
                }
            }
            "refresh" => {
                assert_eq!(r.timeout.as_secs(), 20);
                assert!(r.bearer.is_none());
                tokio::task::yield_now().await;
                if let Some(clock) = &self.advance_clock {
                    clock.store(AT + 600_000, Ordering::SeqCst);
                }
                let body = if self.status == 200 {
                    let mut data: Value = serde_json::from_slice(include_bytes!(
                        "../../tests/fixtures/recorded/slice-alta-top.json"
                    ))?;
                    let url = Url::parse(&r.url)?;
                    let params: std::collections::HashMap<_, _> = url.query_pairs().collect();
                    assert_eq!(r.models, params["models"].split(',').count());
                    assert_eq!(r.hours, data["hourly"]["time"].as_array().unwrap().len());
                    data["elevation"] = json!(params["elevation"].parse::<f64>()?);
                    serde_json::to_vec(&data)?
                } else {
                    vec![]
                };
                Reply {
                    status: self.status,
                    body,
                }
            }
            "snotel" => {
                assert_eq!(r.timeout.as_secs(), 25);
                Reply {
                    status: self.status,
                    body: serde_json::to_vec(&json!([
                        {"stationTriplet":"1308:UT:SNTL","data":[]},
                        {"stationTriplet":"999:UT:SNTL","data":[]},
                        {"stationTriplet":"766:UT:SNTL"},
                    ]))?,
                }
            }
            "amedas" => {
                assert_eq!(r.timeout.as_secs(), 10);
                let body = match r.url.rsplit_once('/').unwrap().1 {
                    "latest_time.txt" => b"2026-11-28T12:20:00+09:00\n".to_vec(),
                    name => {
                        let chunk = name.strip_suffix(".json").unwrap().replace('_', "");
                        serde_json::to_vec(&json!({ format!("{chunk}0000"): {"snow24h":[1,0]} }))?
                    }
                };
                Reply {
                    status: self.status,
                    body,
                }
            }
            "cocorahs" => Reply {
                status: self.status,
                body: serde_json::to_vec(&json!({"results":[{
                    "stationNumber":"VT-WS-19","units":"english","notes":"dropped",
                    "obsDateTime":"2026-11-28T07:00:00+00:00",
                    "depthOfSnowfall":0.0,"depthOfSnowfallIsTrace":true,
                    "depthOfSnowOnGround":3.0,"depthOfSnowOnGroundIsTrace":false,
                }]}))?,
            },
            "nws" => {
                assert_eq!(r.timeout.as_secs(), 15);
                let url = Url::parse(&r.url)?;
                let id = url.path_segments().unwrap().nth(1).unwrap().to_owned();
                let next = url.query_pairs().any(|(k, _)| k == "cursor");
                let (time, pagination) = if next {
                    ("2026-11-19T12:00:00+00:00", json!({}))
                } else {
                    (
                        "2026-11-28T03:00:00+00:00",
                        json!({"next": format!("https://api.weather.gov/stations/{id}/observations?cursor=c")}),
                    )
                };
                Reply {
                    status: self.status,
                    body: serde_json::to_vec(&json!({"features":[{"properties":{
                        "timestamp": time,
                        "temperature":{"unitCode":"wmoUnit:degC","value":-8,"qualityControl":"V"},
                        "windSpeed":{"unitCode":"wmoUnit:km_h-1","value":24.5,"qualityControl":"V"},
                        "windGust":{"unitCode":"wmoUnit:km_h-1","value":null,"qualityControl":"Z"},
                        "windDirection":{"unitCode":"wmoUnit:degree_(angle)","value":150,"qualityControl":"X"},
                    }}],"pagination":pagination}))?,
                }
            }
            _ => unreachable!(),
        };
        self.requests.lock().unwrap().push(r);
        Ok(response)
    }
}

async fn execute(store: &Memory, remote: &Remote) -> Summary {
    run(store, remote, URL, "worker-secret", true, AT, || AT).await
}

#[tokio::test]
async fn fresh_manifest_filters_points_and_reads_each_meta_once_in_parallel() {
    let store = Memory::default();
    let remote = Remote::with_points(&["alta-top", "no-such-point", "alta-top", "alta-base"]);
    let s = execute(&store, &remote).await;
    assert_eq!(s.tracked_source, "fresh");
    assert_eq!(
        (s.resorts, s.points, s.committed, s.errors, s.skipped),
        (1, 2, 2, 0, 0)
    );
    assert_eq!((s.metas, s.fetched), (12, 18));
    let requests = remote.requests.lock().unwrap();
    assert_eq!(
        requests
            .iter()
            .filter(|r| r.kind == "meta")
            .map(|r| &r.url)
            .collect::<HashSet<_>>()
            .len(),
        12
    );
    assert_eq!(remote.peak_metas.load(Ordering::SeqCst), 12);
    let rows = store.rows.lock().unwrap();
    assert_eq!(rows.tracked.as_ref().unwrap(), &["alta-top", "alta-base"]);
    assert_eq!(rows.reads, ["alta-top", "alta-base"]);
    for write in &rows.writes {
        assert_eq!(write["slot"], AT - 20 * 60_000);
        assert!(write["snapshot"].is_object());
    }
}

#[tokio::test]
async fn tracked_cache_failure_and_successful_empty_replacement() {
    let store = Memory::default();
    let mut invalid = Remote::with_points(&["alta-top"]);
    invalid.manifest["catalog"] = "stale".into();
    let s = execute(&store, &invalid).await;
    assert_eq!((s.tracked_source, s.errors, s.points), ("none", 1, 0));
    assert_eq!(invalid.requests.lock().unwrap().len(), 1);
    store.rows.lock().unwrap().tracked = Some(vec!["removed-point".into(), "alta-base".into()]);
    let s = execute(&store, &invalid).await;
    assert_eq!((s.tracked_source, s.errors, s.points), ("cached", 0, 1));
    assert_eq!(store.rows.lock().unwrap().reads, ["alta-base"]);
    let empty = Remote::with_points(&[]);
    let s = execute(&store, &empty).await;
    assert_eq!(
        (s.tracked_source, s.errors, s.points, s.metas),
        ("fresh", 0, 0, 0)
    );
    assert_eq!(empty.requests.lock().unwrap().len(), 1);
    let mut broken = Remote::with_points(&[]);
    broken.manifest = Value::Null;
    let s = execute(&store, &broken).await;
    assert_eq!((s.tracked_source, s.errors, s.points), ("cached", 0, 0));
}

#[tokio::test]
async fn successful_list_source_survives_queue_read_failure() {
    let store = Memory {
        fail_queue: true,
        ..Memory::default()
    };
    let remote = Remote::with_points(&["alta-base"]);
    let s = execute(&store, &remote).await;
    assert_eq!((s.tracked_source, s.errors, s.points), ("fresh", 1, 0));
}

#[tokio::test]
async fn rate_limit_and_budget_stop_dispatch_but_drain_started_work() {
    let points = [
        "alta-base",
        "alta-top",
        "alta-mid",
        "alta-atwater-1308",
        "snowbird-base",
        "snowbird-top",
    ];
    for status in [429, 500] {
        let store = Memory::default();
        let mut remote = Remote::with_points(&points);
        let clock = Arc::new(AtomicI64::new(AT));
        remote.status = status;
        if status == 500 {
            remote.advance_clock = Some(clock.clone());
        }
        let s = run(&store, &remote, URL, "worker-secret", false, AT, || {
            clock.load(Ordering::SeqCst)
        })
        .await;
        assert_eq!(
            (s.points, s.committed, s.skipped, s.failed, s.errors),
            (6, 4, 2, 48, 0)
        );
        assert_eq!(s.limited, status == 429);
        let rows = store.rows.lock().unwrap();
        assert_eq!(rows.reads, &points[..4]);
        assert!(
            rows.writes
                .iter()
                .all(|w| w["snapshot"].is_null() && w["slot"].is_null())
        );
    }
}

#[tokio::test]
async fn meta_failures_are_local_but_store_errors_count() {
    let mut remote = Remote::with_points(&["alta-base", "alta-top"]);
    remote.bad_meta = true;
    let store = Memory {
        fail_point: Some("alta-base".into()),
        ..Memory::default()
    };
    let s = execute(&store, &remote).await;
    assert_eq!((s.metas, s.errors, s.committed, s.points), (11, 1, 1, 2));
    assert!(store.rows.lock().unwrap().writes[0]["snapshot"].is_null());
}

#[tokio::test]
async fn serialization_and_unknown_commit_reread_without_refetch() {
    use WriteState::*;
    for (outcomes, version, commits, conflicts, errors, reads) in [
        (vec![Stale], 0, 0, 1, 0, 0),
        (vec![Serialization], 1, 0, 1, 0, 1),
        (
            vec![Serialization, Serialization, Serialization, Committed],
            0,
            1,
            0,
            0,
            3,
        ),
        (vec![Serialization; 4], 0, 0, 0, 1, 4),
        (vec![Unknown], 1, 1, 0, 0, 1),
        (vec![Unknown], 0, 0, 1, 0, 1),
        (vec![Unknown], 2, 0, 1, 0, 1),
    ] {
        let store = Memory {
            observed_version: version,
            ..Memory::default()
        };
        store.rows.lock().unwrap().outcomes = outcomes.clone().into();
        let remote = Remote::with_points(&["alta-top"]);
        let s = execute(&store, &remote).await;
        assert_eq!(
            (s.committed, s.conflicts, s.errors),
            (commits, conflicts, errors),
            "{outcomes:?}"
        );
        assert_eq!(
            remote
                .requests
                .lock()
                .unwrap()
                .iter()
                .filter(|r| r.kind == "refresh")
                .count(),
            1
        );
        let rows = store.rows.lock().unwrap();
        assert_eq!(rows.version_reads, reads);
        assert_eq!(rows.reads.len(), 1);
        assert_eq!(rows.writes.len(), outcomes.len());
        assert!(rows.writes.windows(2).all(|w| w[0] == w[1]));
    }
}

#[test]
fn slots_use_start_hour_in_utc() {
    assert_eq!(snapshot_slot(AT, true), Some(AT - 20 * 60_000));
    assert_eq!(snapshot_slot(AT, false), None);
    assert_eq!(snapshot_slot(AT + 3_600_000, true), None);
    assert_eq!(snapshot_slot(AT + 2 * 3_600_000, true), None);
}

#[tokio::test]
async fn station_refresh_stores_every_station_and_keeps_them_on_failure() {
    let store = Memory::default();
    let mut remote = Remote::with_points(&[]);
    assert_eq!(
        crate::stations::refresh(&store, &remote, AT).await.unwrap(),
        5
    );
    let requests: Vec<_> = remote
        .requests
        .lock()
        .unwrap()
        .iter()
        .map(|r| (r.kind, r.url.clone()))
        .collect();
    let url = Url::parse(&requests.iter().find(|r| r.0 == "snotel").unwrap().1).unwrap();
    let params: std::collections::HashMap<_, _> = url.query_pairs().collect();
    assert_eq!(params["stationTriplets"], "1308:UT:SNTL,766:UT:SNTL");
    assert_eq!(params["elements"], "SNWD");
    assert_eq!(params["beginDate"], "2026-11-19");
    assert_eq!(params["endDate"], "2026-11-28");
    let amedas: Vec<_> = requests
        .iter()
        .filter(|r| r.0 == "amedas")
        .map(|r| r.1.rsplit_once('/').unwrap().1)
        .collect();
    assert_eq!(
        amedas,
        [
            "latest_time.txt",
            "20261128_12.json",
            "20261128_00.json",
            "20261127_00.json",
            "20261126_00.json",
            "20261125_00.json",
            "20261124_00.json",
            "20261123_00.json",
            "20261122_00.json",
            "20261121_00.json",
        ]
    );
    let stations = store.rows.lock().unwrap().stations.clone();
    let saved = |id: &str| -> Value {
        serde_json::from_str(
            &stations
                .iter()
                .find(|(s, _, at)| s == id && *at == AT)
                .unwrap()
                .1,
        )
        .unwrap()
    };
    assert_eq!(
        saved("1308:UT:SNTL"),
        json!({"stationTriplet":"1308:UT:SNTL","data":[]})
    );
    let niseko = saved("amedas:16217");
    assert_eq!(niseko.as_object().unwrap().len(), 9);
    assert_eq!(niseko["20261128000000"], json!({"snow24h":[1,0]}));
    assert_eq!(niseko["20261121120000"], Value::Null);
    assert_eq!(
        saved("cocorahs:VT-WS-19"),
        json!([{"obsDateTime":"2026-11-28T07:00:00+00:00","depthOfSnowfall":0.0,"depthOfSnowfallIsTrace":true,"depthOfSnowOnGround":3.0,"depthOfSnowOnGroundIsTrace":false}])
    );
    let nws: Vec<_> = requests
        .iter()
        .filter(|r| r.0 == "nws")
        .map(|r| r.1.as_str())
        .collect();
    assert_eq!(nws.len(), 4);
    assert!(nws.contains(
        &"https://api.weather.gov/stations/ALT/observations?start=2026-11-20T03%3A20%3A00.000Z"
    ));
    assert_eq!(
        saved("nws:HDP"),
        json!({"station":"HDP","observations":[
            {"time":"2026-11-28T03:00:00+00:00","tempC":-8,"windKmh":24.5,"gustKmh":null,"directionDeg":null},
            {"time":"2026-11-19T12:00:00+00:00","tempC":-8,"windKmh":24.5,"gustKmh":null,"directionDeg":null},
        ]})
    );
    remote.status = 504;
    let error = crate::stations::refresh(&store, &remote, AT)
        .await
        .unwrap_err();
    assert_eq!(
        error.to_string(),
        "AWDB HTTP 504; AMeDAS HTTP 504; CoCoRaHS HTTP 504; NWS ALT HTTP 504; NWS HDP HTTP 504"
    );
    assert_eq!(store.rows.lock().unwrap().stations.len(), 5);
}
