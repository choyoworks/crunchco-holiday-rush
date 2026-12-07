"""Reconcile the official CrunchCo sample and print its next shippable lots."""

import csv
import json
from collections import Counter
from datetime import date, datetime, timedelta
from decimal import Decimal
from io import StringIO
from urllib.request import urlopen


SOURCE = (
    "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/"
    "90f15b90705043aab2cd79092db925acc3604a62/dataset"
)
SNAPSHOT = date(2026, 12, 11)
LAST_UNSHIPPABLE_DATE = SNAPSHOT + timedelta(days=21)


def read_rows(name):
    with urlopen(f"{SOURCE}/{name}.csv", timeout=15) as response:
        return list(csv.DictReader(StringIO(response.read().decode("utf-8-sig"))))


def index_rows(rows, field):
    indexed = {row[field]: row for row in rows}
    if len(indexed) != len(rows):
        raise ValueError(f"Duplicate {field} in input")
    return indexed


def lot_status(quantity, expires):
    if quantity <= 0:
        return "out_of_stock"
    if expires is None:
        return "unknown_expiry"
    if expires.date() < SNAPSHOT:
        return "expired"
    if expires.date() <= LAST_UNSHIPPABLE_DATE:
        return "too_soon"
    return "shippable"


def main():
    products = index_rows(read_rows("products"), "ID")
    locations = index_rows(read_rows("locations"), "ID")
    lots = index_rows(read_rows("productInventory"), "id")
    counts = Counter()
    quantities = Counter()
    selections = {}

    for lot_id, lot in lots.items():
        product_id = lot["ProductId"]
        location_id = lot["LocationId"]
        if product_id not in products or location_id not in locations:
            raise ValueError(f"Unresolved product or location for lot {lot_id}")
        quantity = Decimal(lot["Quantity"])
        expiry = lot["ExpirationDate"]
        expires = datetime.fromisoformat(expiry) if expiry else None
        status = lot_status(quantity, expires)
        counts[status] += 1
        quantities[status, lot["UoM"]] += quantity
        if status == "shippable":
            key = location_id, product_id
            candidate = expires, lot_id
            selections[key] = min(selections.get(key, candidate), candidate)

    report = {
        "snapshot_date": SNAPSHOT.isoformat(),
        "last_unshippable_date": LAST_UNSHIPPABLE_DATE.isoformat(),
        "lot_counts": dict(sorted(counts.items())),
        "quantity_by_status_and_unit": [
            {"status": status, "unit": unit, "quantity": format(quantity, "f")}
            for (status, unit), quantity in sorted(quantities.items())
        ],
        "next_shippable_lots": [
            {
                "location_id": location_id,
                "product_id": product_id,
                "product_name": products[product_id]["Name"],
                "lot_id": lot_id,
                "expires": expires.isoformat(sep=" "),
                "quantity": lots[lot_id]["Quantity"],
                "unit": lots[lot_id]["UoM"],
            }
            for (location_id, product_id), (expires, lot_id) in sorted(selections.items())
        ],
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
