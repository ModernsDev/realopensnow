use anyhow::{Result, ensure};
use reqwest::Url;
use serde_json::Value;

use crate::{
    io::{Get, Store, Upstream},
    time::local_date,
};

const AWDB: &str = "https://wcc.sc.egov.usda.gov/awdbRestApi/services/v1/data";
const STATIONS: [(&str, &str); 2] = [("alta", "1308:UT:SNTL"), ("snowbird", "766:UT:SNTL")];
const HOUR: i64 = 3_600_000;

pub fn station(resort: &str) -> Option<&'static str> {
    STATIONS.iter().find(|(r, _)| *r == resort).map(|(_, s)| *s)
}

pub async fn refresh(store: &impl Store, upstream: &impl Upstream, now: i64) -> Result<usize> {
    let day = |offset: i64| local_date(now - 8 * HOUR + offset * 24 * HOUR, "UTC");
    let triplets = STATIONS.map(|(_, s)| s).join(",");
    let url = Url::parse_with_params(
        AWDB,
        [
            ("stationTriplets", triplets.as_str()),
            ("elements", "SNWD,TOBS,WSPDV"),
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
    let rows: Vec<(String, String)> = payload
        .iter()
        .filter(|item| item["data"].is_array())
        .filter_map(|item| {
            let triplet = item["stationTriplet"].as_str()?;
            STATIONS
                .iter()
                .any(|(_, s)| *s == triplet)
                .then(|| (triplet.to_owned(), item.to_string()))
        })
        .collect();
    ensure!(!rows.is_empty(), "AWDB returned no stations");
    store.save_stations(&rows, now).await?;
    Ok(rows.len())
}
