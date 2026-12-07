"""Fetch the CrunchCo warehouse's hourly outdoor humidity forecast for SCO."""

import argparse
import base64
import json
import os
from datetime import UTC, datetime, timedelta
from http.client import HTTPConnection
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

WAREHOUSE = "LOC-WARE-001"
POINT = "https://api.weather.gov/points/40.2641,-76.7954"
NWS_HEADERS = {
    "User-Agent": "CrunchCo-SCO-Contest/1.0",
    "Accept": "application/geo+json",
}


def get_json(url):
    with urlopen(Request(url, headers=NWS_HEADERS), timeout=15) as response:
        return json.load(response)


def utc_time(value):
    timestamp = datetime.fromisoformat(value)
    if timestamp.utcoffset() is None:
        raise ValueError("Forecast timestamps must include their UTC offset")
    return timestamp.astimezone(UTC)


def timestamp_text(value):
    return value.isoformat(sep=" ", timespec="seconds").removesuffix("+00:00")


def envelope(issued, start, end, humidity, source, url=""):
    if type(humidity) not in (int, float) or not 0 <= humidity <= 100:
        raise ValueError("Expected relative humidity as a percentage from 0 to 100")
    return {
        "warehouseId": WAREHOUSE,
        "source": source,
        "sourceUrl": url,
        "issuedAtUtc": timestamp_text(issued),
        "periodStartUtc": timestamp_text(start),
        "periodEndUtc": timestamp_text(end),
        "relativeHumidity": humidity,
    }


def current_forecast(now):
    url = get_json(POINT)["properties"]["forecastHourly"]
    target = urlsplit(url)
    if target.scheme != "https" or target.netloc != "api.weather.gov" or not target.path.startswith("/gridpoints/"):
        raise ValueError("The NWS point response did not provide an NWS grid forecast")
    forecast = get_json(url)["properties"]
    issued = utc_time(forecast["generatedAt"])
    if not now - timedelta(hours=6) <= issued <= now + timedelta(minutes=5):
        raise ValueError("NWS forecast generation time is stale or in the future")

    for period in forecast["periods"]:
        start = utc_time(period["startTime"])
        end = utc_time(period["endTime"])
        if now <= start < now + timedelta(hours=2) and end > start:
            humidity = period["relativeHumidity"]
            if humidity["unitCode"] != "wmoUnit:percent":
                raise ValueError("NWS humidity unit was not percent")
            return envelope(issued, start, end, humidity["value"], "nws", url)
    raise ValueError("NWS did not provide a forecast period starting within the next two hours")


def submit_forecast(forecast):
    user = os.environ["CRUNCHCO_SCO_USER"]
    password = os.environ["CRUNCHCO_SCO_PASSWORD"]
    credentials = base64.b64encode(f"{user}:{password}".encode()).decode("ascii")
    connection = HTTPConnection("127.0.0.1", 52773, timeout=15)
    try:
        connection.request(
            "POST", "/csp/crunchco/humidity/forecast", json.dumps(forecast),
            {"Content-Type": "application/json", "Authorization": f"Basic {credentials}"},
        )
        with connection.getresponse() as response:
            if response.status not in (200, 201):
                raise RuntimeError(f"SCO rejected humidity forecast with HTTP {response.status}")
            return json.load(response)
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--submit", action="store_true", help="Send to the local authenticated SCO service")
    parser.add_argument("--replay-value", type=float, help="Synthetic percent for a contest snapshot replay")
    parser.add_argument("--replay-start", default="2026-12-11T18:00:00Z", help="Replay hour with an explicit offset")
    args = parser.parse_args()
    if args.replay_value is None:
        forecast = current_forecast(datetime.now(UTC))
    else:
        start = utc_time(args.replay_start)
        forecast = envelope(start - timedelta(hours=1), start, start + timedelta(hours=1), args.replay_value, "contest-replay")
    print(json.dumps(submit_forecast(forecast) if args.submit else forecast, indent=2))


if __name__ == "__main__":
    main()
