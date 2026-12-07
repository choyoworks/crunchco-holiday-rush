"""Calculate two supplier delivery measures from the pinned CrunchCo snapshot."""

import json
from argparse import ArgumentParser
from collections import Counter, defaultdict
from datetime import date, datetime
from decimal import Decimal

from crunchco_expiry_reference import SNAPSHOT, index_rows, read_rows

SCO_COLUMNS = {
    "suppliers": ("Supplier", {
        "ID": "uid", "Name": "name", "Type": "type", "Status": "status",
        "PrimaryLocation": "primaryLocationId",
    }),
    "purchaseOrders": ("PurchaseOrder", {
        "ID": "uid", "SupplierId": "supplierId", "Status": "orderStatus",
        "PlacedDate": "orderPlacedDate", "ShipTo": "shipToLocationId", "OrderValue": "orderValue",
        "ValueCurrency": "orderCurrency", "RequestShipDate": "requestedShipDate",
        "RequestedDeliveryDate": "requestedDeliveryDate",
    }),
    "purchaseOrderLines": ("PurchaseOrderLine", {
        "ID": "uid", "OrderId": "purchaseOrderId", "lineNumber": "lineNumber",
        "ProductId": "productId", "Quantity": "quantity", "UoM": "unitOfMeasure",
        "Status": "status", "Value": "value", "Currency": "valueCurrency",
    }),
    "supplyShipments": ("SupplyShipment", {
        "ID": "uid", "SupplierId": "supplierId", "Status": "status", "CarrierID": "carrierId",
        "OriginId": "originLocationId", "DestinationId": "destinationLocationId",
        "ShipDate": "actualShipDate", "ETA": "estimatedTimeOfArrival", "DeliveryDate": "deliveredDateTime",
        "RequestedDeliveryDate": "requestedTimeOfArrival", "CommittedDeliveryDate": "committedTimeOfArrival",
    }),
    "supplyShipmentLines": ("SupplyShipmentLine", {
        "ID": "uid", "ShipmentId": "supplyShipmentId", "lineNumber": "lineNumber",
        "OrderLineId": "purchaseOrderLineId", "OrderId": "purchaseOrderId",
        "OrderLineNumber": "purchaseOrderLineNumber", "ProductId": "productId",
        "Quantity": "quantityShipped", "UoM": "unitOfMeasure",
    }),
}

INVENTORY_COLUMNS = {
    "locations": ("Location", {
        "ID": "uid", "Name": "name", "Type": "type", "Status": "status",
    }),
    "products": ("Product", {
        "ID": "uid", "Name": "name", "Type": "type",
    }),
    "productInventory": ("ProductInventory", {
        "id": "uid", "LocationId": "siteLocationId", "ProductId": "productId",
        "Quantity": "quantity", "UoM": "quantityUom", "ExpirationDate": "expirationDate",
    }),
}


def calculate(suppliers, orders, order_lines, shipments, shipment_lines):
    receipts = defaultdict(Counter)
    for shipment_line in shipment_lines.values():
        order_line = order_lines[shipment_line["OrderLineId"]]
        order = orders[order_line["OrderId"]]
        shipment = shipments[shipment_line["ShipmentId"]]
        if (
            shipment_line["OrderId"] != order["ID"]
            or shipment["SupplierId"] != order["SupplierId"]
            or shipment["DestinationId"] != order["ShipTo"]
            or shipment_line["ProductId"] != order_line["ProductId"]
            or shipment_line["UoM"] != order_line["UoM"]
        ):
            raise ValueError(f"Inconsistent shipment line {shipment_line['ID']}")
        if shipment["Status"] != "Delivered" or not shipment["DeliveryDate"]:
            continue
        arrival = datetime.fromisoformat(shipment["DeliveryDate"])
        if arrival.date() <= SNAPSHOT:
            receipts[order_line["ID"]][arrival] += Decimal(shipment_line["Quantity"])

    active_lines = defaultdict(list)
    for line in order_lines.values():
        quantity = Decimal(line["Quantity"])
        if line["Status"] == "Active" and quantity > 0:
            active_lines[line["OrderId"]].append(line)

    order_counts = defaultdict(Counter)
    for order in orders.values():
        if date.fromisoformat(order["PlacedDate"]) > SNAPSHOT:
            continue
        if order["Status"] in {"Cancelled", "Canceled"}:
            continue
        supplier = order_counts[order["SupplierId"]]
        due = date.fromisoformat(order["RequestedDeliveryDate"])
        completions = []
        for line in active_lines[order["ID"]]:
            running = Decimal(0)
            for arrival, quantity in sorted(receipts[line["ID"]].items()):
                running += quantity
                if running >= Decimal(line["Quantity"]):
                    completions.append(arrival.date())
                    break
        if not active_lines[order["ID"]]:
            supplier["no_active_lines"] += 1
        elif len(completions) != len(active_lines[order["ID"]]):
            supplier["open_overdue" if due <= SNAPSHOT else "open_not_due"] += 1
        else:
            supplier["orders_on_time" if max(completions) <= due else "orders_late"] += 1

    shipment_counts = defaultdict(Counter)
    for shipment in shipments.values():
        if shipment["Status"] != "Delivered" or not shipment["DeliveryDate"]:
            continue
        arrival = datetime.fromisoformat(shipment["DeliveryDate"])
        if arrival.date() > SNAPSHOT:
            continue
        supplier = shipment_counts[shipment["SupplierId"]]
        if not shipment["CommittedDeliveryDate"]:
            supplier["shipments_without_commitment"] += 1
            continue
        promise = datetime.fromisoformat(shipment["CommittedDeliveryDate"])
        supplier["shipments_on_time" if arrival <= promise else "shipments_late"] += 1

    if (order_counts.keys() | shipment_counts.keys()) - suppliers.keys():
        raise ValueError("Unresolved supplier in a KPI input")
    return [
        {
            "supplier_id": supplier_id,
            "name": supplier["Name"],
            **{key: order_counts[supplier_id][key] for key in (
                "orders_on_time", "orders_late", "open_overdue", "open_not_due", "no_active_lines"
            )},
            **{key: shipment_counts[supplier_id][key] for key in (
                "shipments_on_time", "shipments_late", "shipments_without_commitment"
            )},
        }
        for supplier_id, supplier in sorted(suppliers.items())
    ]


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--sco-fixture", action="store_true", help="Export mapped rows for the SCO fixture loader")
    parser.add_argument("--include-inventory", action="store_true", help="Include the inventory tables in the SCO fixture")
    args = parser.parse_args()
    if args.include_inventory and not args.sco_fixture:
        parser.error("--include-inventory requires --sco-fixture")
    source_names = tuple(SCO_COLUMNS)
    source = [index_rows(read_rows(name), "ID") for name in source_names]
    suppliers = calculate(*source)
    if args.sco_fixture:
        tables = list(zip(SCO_COLUMNS.values(), source))
        if args.include_inventory:
            tables.extend((mapping, index_rows(read_rows(name), next(iter(mapping[1]))))
                          for name, mapping in INVENTORY_COLUMNS.items())
        fixture = {}
        for (table, columns), rows in tables:
            fixture[table] = {
                "columns": list(columns.values()),
                "rows": [[row[column] or None for column in columns] for row in rows.values()],
            }
        print(json.dumps(fixture))
        return
    report = {
        "snapshot_date": SNAPSHOT.isoformat(),
        "source_counts": dict(zip(source_names, map(len, source))),
        "suppliers": suppliers,
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
