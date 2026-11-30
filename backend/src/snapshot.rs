use anyhow::Result;
use jiff::Timestamp;
use serde::Serialize;
use serde_json::{Value, json};

use crate::aggregate::forecast_batch;
use crate::catalog::{Point, Resort, catalog};
use crate::models::{MODELS, snapshot_units};

const QUANTITY: &str = "new_snow_depth";

fn nonnegative(value: &Value) -> Option<f64> {
    value.as_f64().filter(|n| n.is_finite() && *n >= 0.0)
}

pub fn hourly_snow(data: &Value) -> Value {
    let time = data["hourly"]["time"]
        .as_array()
        .expect("validated hourly time");
    let values = MODELS.map(|id| {
        let key = format!("snowfall_{id}");
        let column = data["hourly"][&key].as_array()?;
        (data["hourly_units"][&key] == "cm" && column.len() == time.len())
            .then(|| column.iter().map(nonnegative).collect::<Vec<_>>())
    });
    json!({"quantity": QUANTITY, "unit": "cm", "firstEnd": time.first().and_then(Value::as_f64).map(|t| t * 1000.0), "values": values})
}

#[derive(Debug, Clone, Serialize)]
pub struct SnapshotContent {
    pub fetched_at_ms: i64,
    pub payload: Value,
    pub hourly_snow: Option<Value>,
}

pub fn snapshot(
    data: &Value,
    resort: &Resort,
    point: &Point,
    requested: &str,
    fetched: &str,
) -> Result<SnapshotContent> {
    let mut payload = forecast_batch(data, resort, point, requested, fetched, 7)?;
    payload["issuedAt"] = Value::Null;
    payload["units"] = snapshot_units();
    let hourly_snow = (point.id == catalog().waterbury).then(|| hourly_snow(data));
    Ok(SnapshotContent {
        fetched_at_ms: fetched.parse::<Timestamp>()?.as_millisecond(),
        payload,
        hourly_snow,
    })
}
