use std::{env, fs, path::Path};

use anyhow::{Context, Result, ensure};
use realopensnow::{
    db::Db,
    io::{Store, WriteState},
    refresh::{Commit, PayloadWrite},
    snapshot::SnapshotContent,
};
use serde_json::{Value, json};

const NOW: i64 = 20_000 * 86_400_000;

fn snapshot(point: &str, label: &str, fetched: i64) -> SnapshotContent {
    SnapshotContent {
        fetched_at_ms: fetched,
        payload: json!({"query": {"pointId": point}, "label": label}),
        hourly_snow: Some(json!({"label": label})),
    }
}

fn commit(point: &str, version: i64, label: &str, fetched: i64) -> Commit {
    let snapshot = snapshot(point, label, fetched);
    Commit {
        expected_version: version,
        config: "config".into(),
        state: json!({"label":label}),
        series: json!({"start":0,"models":{}}),
        payload: PayloadWrite::Set {
            built_date: "2026-11-28".into(),
            payload: snapshot.payload.clone(),
        },
        snapshot: Some(snapshot),
        fetched: 1,
        failed: 0,
        limited: false,
    }
}

async fn migrate(db: &Db) -> Result<()> {
    let folder = Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations");
    let mut files = fs::read_dir(folder)?
        .map(|f| f.map(|e| e.path()))
        .collect::<std::io::Result<Vec<_>>>()?;
    files.sort();
    let conn = db.connection().await?;
    for file in files {
        let source = fs::read_to_string(&file)?;
        let source = if source.starts_with("CREATE INDEX ASYNC ")
            || source.starts_with("CREATE UNIQUE INDEX ASYNC ")
        {
            source.replacen("INDEX ASYNC ", "INDEX ", 1)
        } else {
            source
        };
        conn.execute(&*source, &[])
            .await
            .with_context(|| format!("migration {}", file.display()))?;
    }
    Ok(())
}

async fn snapshots(db: &Db, point: &str) -> Result<Vec<(i64, Value)>> {
    db.connection()
        .await?
        .query(
            "SELECT id,payload FROM snow.snapshots WHERE point=$1 ORDER BY fetched_at DESC,id DESC",
            &[&point],
        )
        .await?
        .into_iter()
        .map(|r| Ok((r.try_get(0)?, serde_json::from_str(r.try_get(1)?)?)))
        .collect()
}

async fn run(db: &Db) -> Result<()> {
    migrate(db).await?;
    ensure!(db.queue().await? == (false, vec![]), "uninitialized queue");
    db.connection()
        .await?
        .execute("INSERT INTO snow.tracked VALUES ('imported')", &[])
        .await?;
    ensure!(
        db.queue().await? == (false, vec!["imported".into()]),
        "tracked rows before first sync"
    );
    let (a, b) = ("point-a", "point-b");
    db.replace_tracked(&[a.into(), b.into()], NOW).await?;
    ensure!(
        db.queue().await? == (true, vec![a.into(), b.into()]),
        "tracked replacement"
    );
    let (row_a, row_b) = tokio::try_join!(db.load_point(a), db.load_point(a))?;
    ensure!(
        row_a.version == 0 && row_b.version == 0 && !row_a.built && row_a.state.is_null(),
        "concurrent first write"
    );
    let left = commit(a, row_a.version, "left", NOW - 2);
    let right = commit(a, row_b.version, "right", NOW - 1);
    let (l, r) = tokio::try_join!(
        db.commit(a, &left, Some(10), NOW),
        db.commit(a, &right, Some(11), NOW)
    )?;
    let (winner, slot) = match (l, r) {
        (WriteState::Committed, WriteState::Stale) => ("left", 10),
        (WriteState::Stale, WriteState::Committed) => ("right", 11),
        states => anyhow::bail!("expected one concurrent CAS winner: {states:?}"),
    };
    let history = snapshots(db, a).await?;
    ensure!(
        history.len() == 1 && history[0].1["label"] == winner,
        "stale transaction wrote a snapshot"
    );
    let first_id = history[0].0;
    let (latest, payload) = db
        .tracked_forecast(a, false)
        .await?
        .context("missing committed forecast")?;
    ensure!(
        latest.series.is_null()
            && latest.version == 1
            && latest.state["label"] == winner
            && payload["label"] == winner,
        "partial CAS write"
    );
    ensure!(
        db.queue().await? == (true, vec![b.into(), a.into()]),
        "new point must come first"
    );
    let mut next = commit(a, 1, "next", NOW);
    next.payload = PayloadWrite::Keep;
    let other = commit(b, db.load_point(b).await?.version, "other", NOW);
    let (l, r) = tokio::try_join!(
        db.commit(a, &next, Some(slot + 100), NOW),
        db.commit(b, &other, Some(slot + 100), NOW)
    )?;
    ensure!(
        l == WriteState::Committed && r == WriteState::Committed,
        "cross-point slot contention"
    );
    let updated_history = snapshots(db, a).await?;
    ensure!(
        updated_history.len() == 2
            && updated_history[0].1["label"] == "next"
            && updated_history[0].0 > first_id,
        "first concurrent slot missing"
    );
    let other_history = snapshots(db, b).await?;
    ensure!(
        other_history.len() == 1
            && other_history[0].0 > first_id
            && other_history[0].0 != updated_history[0].0
            && other_history[0].1["label"] == "other",
        "cross-point snapshot missing"
    );
    let (state, payload) = db
        .tracked_forecast(a, true)
        .await?
        .context("expected kept forecast")?;
    ensure!(
        state.series == next.series
            && state.version == 2
            && state.state["label"] == "next"
            && payload["label"] == winner,
        "keep payload"
    );
    let mut clear = commit(a, 2, "clear", NOW);
    clear.payload = PayloadWrite::Clear;
    ensure!(
        db.commit(a, &clear, Some(slot), NOW).await? == WriteState::Committed
            && db.tracked_forecast(a, false).await?.is_none(),
        "clear payload"
    );
    ensure!(
        snapshots(db, a).await? == updated_history,
        "duplicate slot replaced an existing snapshot"
    );
    ensure!(
        db.version(a).await? == 3 && db.load_point(a).await?.built_date.is_none(),
        "clear date and increment version"
    );
    db.replace_tracked(&[], NOW + 1).await?;
    ensure!(
        db.queue().await? == (true, vec![]) && db.tracked_forecast(b, false).await?.is_none(),
        "empty sync and untracked visibility"
    );

    Ok(())
}

#[tokio::test]
#[ignore = "requires a disposable PostgreSQL database in DATABASE_URL"]
async fn postgres() -> Result<()> {
    env::var("DATABASE_URL")
        .context("DATABASE_URL must point to a disposable PostgreSQL database")?;
    let db = Db::from_env().await?;
    db.connection()
        .await?
        .batch_execute("CREATE SCHEMA snow")
        .await
        .context("test requires a database without a snow schema")?;
    let result = run(&db).await;
    db.connection()
        .await?
        .batch_execute("DROP SCHEMA snow CASCADE")
        .await?;
    result
}
