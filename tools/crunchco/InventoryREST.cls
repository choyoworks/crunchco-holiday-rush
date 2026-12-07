Class CrunchCo.InventoryREST Extends %CSP.REST
{

Parameter SNAPSHOT = "2026-12-11";
Parameter CUTOFF = "2027-01-02 00:00:00";

XData UrlMap
{
<Routes>
    <Route Url="/dashboard" Method="GET" Call="Dashboard"/>
    <Route Url="/inventory/:location/:product/fefo" Method="GET" Call="SelectLot"/>
    <Route Url="/humidity/forecast" Method="POST" Call="IngestHumidity"/>
</Routes>
}

ClassMethod Dashboard() As %Status
{
    Quit ##class(CrunchCo.Dashboard).Render(..#SNAPSHOT, ..#CUTOFF)
}

ClassMethod SelectLot(location As %String, product As %String) As %Status
{
    Set productRow = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Product WHERE uid = ?", product)
    If productRow.%SQLCODE < 0 Quit ..Send("500 Internal Server Error", {"error":"inventory_unavailable"})
    If 'productRow.%Next() Quit ..Send("404 Not Found", {"error":"unknown_product"})

    Set locationRow = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Location WHERE uid = ?", location)
    If locationRow.%SQLCODE < 0 Quit ..Send("500 Internal Server Error", {"error":"inventory_unavailable"})
    If 'locationRow.%Next() Quit ..Send("404 Not Found", {"error":"unknown_location"})

    Set sql = "SELECT TOP 1 uid, quantity, quantityUom, expirationDate FROM SC_Data.ProductInventory "
    Set sql = sql _ "WHERE siteLocationId = ? AND productId = ? AND quantity > 0 AND expirationDate >= ? "
    Set sql = sql _ "ORDER BY expirationDate, uid"
    Set row = ##class(%SQL.Statement).%ExecDirect(, sql, location, product, ..#CUTOFF)
    If row.%SQLCODE < 0 Quit ..Send("500 Internal Server Error", {"error":"inventory_unavailable"})

    Set body = {"locationId":(location),"productId":(product),"snapshotDate":(..#SNAPSHOT),"firstEligibleExpiry":(..#CUTOFF)}
    If row.%Next() {
        Set lot = {"inventoryId":(row.%Get("uid")),"unit":(row.%Get("quantityUom")),"expiresAt":(row.%Get("expirationDate"))}
        Do lot.%Set("quantity", row.%Get("quantity"), "number")
        Do body.%Set("lot", lot)
    } Else {
        Do body.%Set("lot", "", "null")
    }
    If row.%SQLCODE < 0 Quit ..Send("500 Internal Server Error", {"error":"inventory_unavailable"})
    Quit ..Send("200 OK", body)
}

ClassMethod Send(status As %String, body As %DynamicObject) As %Status [ Private ]
{
    Set %response.Status = status
    Set %response.ContentType = "application/json"
    Write body.%ToJSON()
    Quit 1
}

ClassMethod IngestHumidity() As %Status
{
    If '$SYSTEM.Security.Check("SC_Data_API", "WRITE") Quit ..Send("403 Forbidden", {"error":"forecast_write_forbidden"})
    Try {
        Set body = ##class(%DynamicObject).%FromJSON(%request.Content)
    } Catch {
        Set body = ""
    }
    If '$IsObject(body) Quit ..Send("400 Bad Request", {"error":"invalid_json"})
    If 'body.%IsA("%DynamicObject") Quit ..Send("400 Bad Request", {"error":"invalid_json"})
    Set problem = ##class(CrunchCo.HumidityForecast).InputError(body)
    If problem'="" Quit ..Send("400 Bad Request", {"error":(problem)})

    Set sc = ##class(CrunchCo.HumidityForecast).Store(body, .result)
    If '$SYSTEM.Status.IsOK(sc) Quit ..Send("500 Internal Server Error", {"error":"forecast_write_failed"})
    If result.%IsDefined("error") Quit ..Send("404 Not Found", result)
    Quit ..Send($Select(result.created:"201 Created",1:"200 OK"), result)
}

}
