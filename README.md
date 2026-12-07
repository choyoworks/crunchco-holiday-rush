# CrunchCo warehouse dashboard

**TL;DR** — Load the official CrunchCo sample into Supply Chain Orchestrator (SCO), install two native KPIs, and open one dashboard to check warehouse humidity, supplier delivery, and the first shippable lot for each product.

## Install on a fresh SCO instance

Use Python 3.11 or newer and Docker Compose 2.24.4 or newer. The following commands run from this repository's root in a POSIX shell. They use the contest-linked [SCO Community Edition starter](https://openexchange.intersystems.com/package/sc-developer-contest-setup) pinned to the revision for SCO `2026.1-1.7.3`. Both published ports bind to loopback.

```sh
SCO_SETUP="$(mktemp -d "${TMPDIR:-/var/tmp}/crunchco-review.XXXXXX")/sco-starter"
git clone https://github.com/intersystems-community/sco-community-setup-example.git "$SCO_SETUP"
git -C "$SCO_SETUP" checkout --detach 6e0119435e209739f59cb325ce68c5f5433b1f76
sudo install -d -o 51773 -g 51773 -m 0750 "$SCO_SETUP/external"
sco_compose() {
  docker compose -p crunchco-review -f "$SCO_SETUP/docker-compose.yml" \
    -f "$PWD/tools/crunchco/compose.loopback.yml" "$@"
}
sco_compose up -d --wait --wait-timeout 120
sco_compose ps
```

Use a filesystem that supports Linux file ownership for the starter directory. On WSL, keep it on the Linux filesystem. The pinned SCO image runs as UID and GID `51773` and needs write access to `external`.

From this repository's root, generate the native fixture from the pinned contest snapshot:

```sh
python tools/crunchco_supplier_reference.py --sco-fixture --include-inventory > crunchco-fixture.json
SCO_CONTAINER="$(sco_compose ps -q sco)"
docker cp tools/crunchco "$SCO_CONTAINER:/tmp/crunchco"
docker cp crunchco-fixture.json "$SCO_CONTAINER:/tmp/crunchco-fixture.json"
docker exec -it "$SCO_CONTAINER" iris session IRIS
```

Wait for the SCO instance to initialize before opening its ObjectScript terminal. Run the following from that terminal. Proceed only when each command reports success. The fixture loader requires empty target tables and loads all eight tables in one transaction.

```objectscript
ZN "SC"
Do $SYSTEM.Status.DisplayError($SYSTEM.OBJ.Load("/tmp/crunchco/SupplierFixture.cls","ck"))
Do $SYSTEM.Status.DisplayError($SYSTEM.OBJ.Load("/tmp/crunchco/Install.cls","ck"))
Do $SYSTEM.Status.DisplayError(##class(CrunchCo.SupplierFixture).LoadAll("/tmp/crunchco-fixture.json"))
Do $SYSTEM.Status.DisplayError(##class(CrunchCo.Install).Configure("/tmp/crunchco"))
```

Register the authenticated application from the terminal using an SCO administrator authorized to configure web applications:

```objectscript
ZN "%SYS"
Set p("Type")=2,p("NameSpace")="SC",p("DispatchClass")="CrunchCo.InventoryREST",p("AutheEnabled")=32,p("Enabled")=1,p("UseCookies")=0
If '##class(Security.Applications).Exists("/csp/crunchco") Do $SYSTEM.Status.DisplayError(##class(Security.Applications).Create("/csp/crunchco",.p))
```

Open `http://127.0.0.1:52773/csp/crunchco/dashboard`. Use an authenticated reader with namespace database read permission and SQL `SELECT` on `CrunchCo.SupplierOrderPerformance`, `CrunchCo.HumidityForecast` and `SC_Data.ProductInventory`. The individual FEFO endpoint also reads `SC_Data.Product` and `SC_Data.Location`. The native KPI endpoint uses the SCO analytics service role. [SCO security roles](https://docs.intersystems.com/supplychain20261/csp/docbook/DocBook.UI.Page.cls?KEY=SCINTRO_roles)

When finished with the review, run `sco_compose stop` from the same shell to stop the two services and retain their data.

## Walkthrough

1. **Supplier delivery.** The pinned snapshot contains 1,250 completed orders with a due date. Of those, 1,021 arrived on time. The dashboard lists 32 overdue open orders separately. The native KPI at `/api/SC/scbi/v1/kpi/values/CrunchCoSupplierOnTimeOrders?expandDimension=supplier` reports each supplier's raw counts.
2. **Expiry.** The dashboard selects the earliest eligible lot with stock within each warehouse and product, using the inventory ID to break ties. The December 11 snapshot excludes stock expiring through January 1. At `/csp/crunchco/inventory/LOC-WARE-001/PART004/fefo`, the sample returns the 93-unit lot expiring January 4.
3. **Humidity.** A fresh install has no weather observations. To fetch and submit the current NWS forecast, set `CRUNCHCO_SCO_USER` and `CRUNCHCO_SCO_PASSWORD` in the local process environment for an authorized forecast writer and run `python tools/crunchco_humidity.py --submit`. The importer needs Internet access to the NWS feed and `SC_Data_API` write permission for the authenticated route. Forecast periods at or above 80% flag humidity risk. UTC forecast times are displayed separately from the fixed fixture date. Synthetic replay rows are excluded from the dashboard and native NWS KPI. After import, rebuild the native humidity cube in `SC` with `Do ##class(%DeepSee.Utils).%BuildCube("CrunchCoHumidityRiskCube",0)` to refresh that KPI.

## Bonus Table

| Technology bonus | Evidence |
| --- | --- |
| Docker | [Loopback Compose configuration](tools/crunchco/compose.loopback.yml), [launch and fixture commands](#install-on-a-fresh-sco-instance), and [reviewer walkthrough](#walkthrough). |
