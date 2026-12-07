use anyhow::{Result, ensure};
use jiff::{Span, civil::Date};
use reqwest::Url;
use serde_json::{Map, Value, json};

use crate::{
    io::{Get, Store, Upstream},
    time::{iso_ms, local_date},
};

const AWDB: &str = "https://wcc.sc.egov.usda.gov/awdbRestApi/services/v1/data";
const AMEDAS: &str = "https://www.jma.go.jp/bosai/amedas/data";
const COCORAHS: &str = "https://api2.cocorahs.org/api/DailyPrecipObs?stationField=StationNumber&stationFieldValue=VT-WS-19&sortField=ObsDateTime&sortDir=DESC&units=US&limit=8";
const NWS: &str = "https://api.weather.gov/stations";
const SNOTEL: [&str; 2] = ["1308:UT:SNTL", "766:UT:SNTL"];
const NWS_STATIONS: [&str; 2] = ["ALT", "HDP"];
const NISEKO: &str = "amedas:16217";
const STOWE: &str = "cocorahs:VT-WS-19";
const STATIONS: [(&str, &[&str]); 4] = [
    ("alta", &[SNOTEL[0], "nws:ALT"]),
    ("snowbird", &[SNOTEL[1], "nws:HDP"]),
    ("niseko", &[NISEKO]),
    ("stowe", &[STOWE]),
];
const NWS_PAGES: usize = 4;
const HOUR: i64 = 3_600_000;
const PAST_DAYS: i64 = 8;

type Rows = Vec<(String, String)>;

pub fn stations(resort: &str) -> Option<&'static [&'static str]> {
    STATIONS.iter().find(|(r, _)| *r == resort).map(|(_, s)| *s)
}

pub async fn refresh(store: &impl Store, upstream: &impl Upstream, now: i64) -> Result<usize> {
    let (snotel, amedas, cocorahs, alt, hdp) = tokio::join!(
        snotel(upstream, now),
        amedas(upstream),
        cocorahs(upstream),
        nws(upstream, NWS_STATIONS[0], now),
        nws(upstream, NWS_STATIONS[1], now)
    );
    let mut rows = Vec::new();
    let mut errors = Vec::new();
    for result in [snotel, amedas, cocorahs, alt, hdp] {
        match result {
            Ok(saved) => rows.extend(saved),
            Err(error) => errors.push(format!("{error:#}")),
        }
    }
    if !rows.is_empty() {
        store.save_stations(&rows, now).await?;
    }
    ensure!(errors.is_empty(), "{}", errors.join("; "));
    Ok(rows.len())
}

async fn snotel(upstream: &impl Upstream, now: i64) -> Result<Rows> {
    let day = |offset: i64| local_date(now - 8 * HOUR + offset * 24 * HOUR, "UTC");
    let triplets = SNOTEL.join(",");
    let url = Url::parse_with_params(
        AWDB,
        [
            ("stationTriplets", triplets.as_str()),
            ("elements", "SNWD"),
            ("duration", "HOURLY"),
            ("periodRef", "END"),
            ("beginDate", &day(-8)?),
            ("endDate", &day(1)?),
            ("centralTendencyType", "NONE"),
            ("returnFlags", "true"),
        ],
    )?;
    let reply = upstream.get(Get::new("snotel", url, 0, 0, 25)).await?;
    ensure!(reply.status == 200, "AWDB HTTP {}", reply.status);
    let payload: Vec<Value> = serde_json::from_slice(&reply.body)?;
    let rows: Rows = payload
        .iter()
        .filter(|item| item["data"].is_array())
        .filter_map(|item| {
            let triplet = item["stationTriplet"].as_str()?;
            SNOTEL
                .contains(&triplet)
                .then(|| (triplet.to_owned(), item.to_string()))
        })
        .collect();
    ensure!(!rows.is_empty(), "AWDB returned no stations");
    Ok(rows)
}

async fn amedas(upstream: &impl Upstream) -> Result<Rows> {
    let reply = upstream
        .get(Get::new(
            "amedas",
            format!("{AMEDAS}/latest_time.txt"),
            0,
            0,
            10,
        ))
        .await?;
    ensure!(reply.status == 200, "AMeDAS HTTP {}", reply.status);
    let latest = String::from_utf8(reply.body)?;
    let latest = latest.trim();
    ensure!(
        latest.len() == 25 && latest.ends_with("+09:00"),
        "AMeDAS latest time {latest:?}"
    );
    let today: Date = latest[..10].parse()?;
    let block = latest[11..13].parse::<u8>()? / 3 * 3;
    let mut chunks = vec![format!("{}_{block:02}", today.strftime("%Y%m%d"))];
    for offset in 0..PAST_DAYS {
        let chunk = format!(
            "{}_00",
            today
                .checked_sub(Span::new().days(offset))?
                .strftime("%Y%m%d")
        );
        if !chunks.contains(&chunk) {
            chunks.push(chunk);
        }
    }
    let mut merged = Map::new();
    for chunk in chunks {
        let url = format!("{AMEDAS}/point/16217/{chunk}.json");
        let reply = upstream.get(Get::new("amedas", url, 0, 0, 10)).await?;
        ensure!(reply.status == 200, "AMeDAS {chunk} HTTP {}", reply.status);
        let Value::Object(rows) = serde_json::from_slice(&reply.body)? else {
            anyhow::bail!("AMeDAS {chunk} is not an object");
        };
        merged.extend(rows);
    }
    Ok(vec![(NISEKO.into(), Value::Object(merged).to_string())])
}

async fn cocorahs(upstream: &impl Upstream) -> Result<Rows> {
    let reply = upstream
        .get(Get::new("cocorahs", COCORAHS, 0, 0, 10))
        .await?;
    ensure!(reply.status == 200, "CoCoRaHS HTTP {}", reply.status);
    let payload: Value = serde_json::from_slice(&reply.body)?;
    let results = payload["results"]
        .as_array()
        .ok_or_else(|| anyhow::anyhow!("CoCoRaHS returned no results"))?;
    let rows = results
        .iter()
        .map(|row| {
            ensure!(
                row["stationNumber"] == "VT-WS-19" && row["units"] == "english",
                "CoCoRaHS returned another station or unit"
            );
            Ok(json!({
                "obsDateTime": row["obsDateTime"],
                "depthOfSnowfall": row["depthOfSnowfall"],
                "depthOfSnowfallIsTrace": row["depthOfSnowfallIsTrace"],
                "depthOfSnowOnGround": row["depthOfSnowOnGround"],
                "depthOfSnowOnGroundIsTrace": row["depthOfSnowOnGroundIsTrace"],
            }))
        })
        .collect::<Result<Vec<_>>>()?;
    Ok(vec![(STOWE.into(), Value::Array(rows).to_string())])
}

async fn nws(upstream: &impl Upstream, id: &str, now: i64) -> Result<Rows> {
    let start = now - PAST_DAYS * 24 * HOUR;
    let mut url = Url::parse_with_params(
        &format!("{NWS}/{id}/observations"),
        [("start", iso_ms(start)?)],
    )?
    .to_string();
    let mut observations = Vec::new();
    for _ in 0..NWS_PAGES {
        let reply = upstream.get(Get::new("nws", &url, 0, 0, 15)).await?;
        ensure!(reply.status == 200, "NWS {id} HTTP {}", reply.status);
        let page: Value = serde_json::from_slice(&reply.body)?;
        let features = page["features"]
            .as_array()
            .ok_or_else(|| anyhow::anyhow!("NWS {id} returned no features"))?;
        let mut oldest = i64::MAX;
        for feature in features {
            let p = &feature["properties"];
            let time = p["timestamp"]
                .as_str()
                .ok_or_else(|| anyhow::anyhow!("NWS {id} observation has no timestamp"))?;
            oldest = oldest.min(time.parse::<jiff::Timestamp>()?.as_millisecond());
            observations.push(json!({
                "time": time,
                "tempC": nws_value(p, "temperature", "wmoUnit:degC")?,
                "windKmh": nws_value(p, "windSpeed", "wmoUnit:km_h-1")?,
                "gustKmh": nws_value(p, "windGust", "wmoUnit:km_h-1")?,
                "directionDeg": nws_value(p, "windDirection", "wmoUnit:degree_(angle)")?,
            }));
        }
        match page["pagination"]["next"].as_str() {
            Some(next) if !features.is_empty() && oldest > start => url = next.to_owned(),
            _ => break,
        }
    }
    ensure!(
        !observations.is_empty(),
        "NWS {id} returned no observations"
    );
    Ok(vec![(
        format!("nws:{id}"),
        json!({"station": id, "observations": observations}).to_string(),
    )])
}

fn nws_value(properties: &Value, field: &str, unit: &str) -> Result<Value> {
    let measure = &properties[field];
    if measure["value"].is_null() || measure["qualityControl"] == "X" {
        return Ok(Value::Null);
    }
    ensure!(
        measure["unitCode"] == unit,
        "NWS {field} unit {}",
        measure["unitCode"]
    );
    Ok(measure["value"].clone())
}
