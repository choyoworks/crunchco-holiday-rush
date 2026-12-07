Class CrunchCo.Dashboard
{

ClassMethod Render(snapshot As %String, cutoff As %String) As %Status
{
    Set suppliers = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId,supplierName,ordersOnTime,ordersLate,openOverdue,openNotDue FROM CrunchCo.SupplierOrderPerformance ORDER BY supplierId")
    Set weather = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 24 WarehouseId,StartsAtUtc,EndsAtUtc,RelativeHumidity,IssueUid FROM CrunchCo.HumidityForecast WHERE WeatherSource = 'nws' ORDER BY StartsAtUtc DESC, WarehouseId")
    Set sql = "SELECT i.siteLocationId,i.productId,i.uid,i.quantity,i.quantityUom,i.expirationDate FROM SC_Data.ProductInventory i "
    Set sql = sql _ "WHERE i.quantity > 0 AND i.expirationDate >= ? AND NOT EXISTS (SELECT 1 FROM SC_Data.ProductInventory earlier "
    Set sql = sql _ "WHERE earlier.siteLocationId = i.siteLocationId AND earlier.productId = i.productId AND earlier.quantity > 0 "
    Set sql = sql _ "AND earlier.expirationDate >= ? AND (earlier.expirationDate < i.expirationDate OR "
    Set sql = sql _ "(earlier.expirationDate = i.expirationDate AND earlier.uid < i.uid))) ORDER BY i.siteLocationId,i.productId"
    Set lots = ##class(%SQL.Statement).%ExecDirect(, sql, cutoff, cutoff)

    Set supplierHtml = "", onTime = 0, completed = 0, overdue = 0
    While suppliers.%Next() {
        Set supplierTotal = +suppliers.%Get("ordersOnTime") + +suppliers.%Get("ordersLate")
        Set onTime = onTime + +suppliers.%Get("ordersOnTime"), completed = completed + supplierTotal
        Set overdue = overdue + +suppliers.%Get("openOverdue")
        Set supplierHtml = supplierHtml _ "<tr>" _ ..Cell(suppliers.%Get("supplierName")) _ ..Cell(suppliers.%Get("ordersOnTime"))
        Set supplierHtml = supplierHtml _ ..Cell(supplierTotal) _ ..Cell(suppliers.%Get("openOverdue")) _ ..Cell(suppliers.%Get("openNotDue")) _ "</tr>"
    }
    Set threshold = ##class(CrunchCo.HumidityForecast).#ALERTTHRESHOLD
    Set weatherHtml = ""
    While weather.%Next() {
        Set humidity = +weather.%Get("RelativeHumidity")
        Set weatherHtml = weatherHtml _ "<tr>" _ ..Cell(weather.%Get("WarehouseId")) _ ..Cell(weather.%Get("StartsAtUtc"))
        Set weatherHtml = weatherHtml _ ..Cell(weather.%Get("EndsAtUtc")) _ ..Cell(humidity _ "%")
        Set weatherHtml = weatherHtml _ ..Cell($Select(humidity>=threshold:"Risk",1:"Below threshold")) _ ..Cell(weather.%Get("IssueUid")) _ "</tr>"
    }
    Set lotHtml = "", lotCount = 0
    While lots.%Next() {
        Set lotCount = lotCount + 1
        Set lotHtml = lotHtml _ "<tr>" _ ..Cell(lots.%Get("siteLocationId")) _ ..Cell(lots.%Get("productId")) _ ..Cell(lots.%Get("uid"))
        Set lotHtml = lotHtml _ ..Cell(lots.%Get("quantity") _ " " _ lots.%Get("quantityUom")) _ ..Cell(lots.%Get("expirationDate")) _ "</tr>"
    }
    If (suppliers.%SQLCODE<0)!(weather.%SQLCODE<0)!(lots.%SQLCODE<0) {
        Set %response.Status = "500 Internal Server Error", %response.ContentType = "text/plain"
        Write "Dashboard data unavailable."
        Quit 1
    }

    Set %response.ContentType = "text/html; charset=utf-8"
    Do %response.SetHeader("Cache-Control", "no-store")
    Write "<!doctype html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width, initial-scale=1'><title>CrunchCo warehouse dashboard</title>"
    Write "<style>body{margin:0;background:#eef2f5;color:#102d3c;font:16px system-ui,sans-serif}header,main{padding:1.4rem max(1rem,calc((100vw - 72rem)/2))}"
    Write "header{color:#fff;background:#123848}h1,h2{margin:0 0 .65rem}header p{margin:0}section{background:#fff;margin-bottom:1rem;padding:1.25rem;border:1px solid #ccd8df;border-radius:.65rem}"
    Write ".table{overflow:auto}table{border-collapse:collapse;width:100%;text-align:left;font-variant-numeric:tabular-nums}th,td{padding:.55rem .75rem;border-bottom:1px solid #dbe3e8}th{background:#f0f5f6}td{overflow-wrap:anywhere}p{margin:.15rem 0 .8rem}</style></head>"
    Write "<body><header><h1>CrunchCo warehouse dashboard</h1><p>Inventory and supplier snapshot ",$ZCONVERT(snapshot,"O","HTML"),"</p></header><main>"
    Write "<section><h2>Warehouse humidity</h2><p>Latest 24 NWS forecast periods, UTC. Risk threshold ",threshold,"%.</p>"
    If weatherHtml="" Set weatherHtml="<tr><td colspan='6'>No NWS forecast periods are stored.</td></tr>"
    Write "<div class='table'><table aria-label='Warehouse humidity'><thead><tr><th>Warehouse</th><th>Start</th><th>End</th><th>Humidity</th><th>Status</th><th>Issue ID</th></tr></thead><tbody>",weatherHtml,"</tbody></table></div></section>"
    Write "<section><h2>Supplier on-time delivery</h2><p>",onTime," of ",completed," completed orders arrived on time. ",overdue," open orders were overdue.</p>"
    Write "<div class='table'><table aria-label='Supplier delivery'><thead><tr><th>Supplier</th><th>On time</th><th>Completed</th><th>Open overdue</th><th>Open not due</th></tr></thead><tbody>",supplierHtml,"</tbody></table></div></section>"
    Write "<section><h2>First eligible lot by product</h2><p>",lotCount," warehouse and product combinations. First eligible expiry ",$ZCONVERT(cutoff,"O","HTML"),".</p>"
    Write "<div class='table'><table aria-label='First eligible lot'><thead><tr><th>Warehouse</th><th>Product</th><th>Inventory ID</th><th>Quantity</th><th>Expiry</th></tr></thead><tbody>",lotHtml,"</tbody></table></div></section></main></body></html>"
    Quit 1
}

ClassMethod Cell(value As %String) As %String [ Private ]
{
    Quit "<td>" _ $ZCONVERT(value,"O","HTML") _ "</td>"
}

}
