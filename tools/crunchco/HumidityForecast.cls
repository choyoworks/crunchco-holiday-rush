Include %occStatus

Class CrunchCo.HumidityForecast Extends %Persistent
{

Parameter ALERTTHRESHOLD = 80;

Property WarehouseId As %String(MAXLEN = 80) [ Required ];
Property WeatherSource As %String(MAXLEN = 24) [ Required ];
Property SourceUrl As %String(MAXLEN = 200);
Property IssuedAtUtc As %TimeStamp [ Required ];
Property StartsAtUtc As %TimeStamp [ Required ];
Property EndsAtUtc As %TimeStamp [ Required ];
Property RelativeHumidity As %Numeric(MINVAL = 0, MAXVAL = 100) [ Required ];
Property IssueUid As %String(MAXLEN = 256);

Index PeriodKey On (WarehouseId, WeatherSource, StartsAtUtc) [ Unique ];

ClassMethod InputError(entry As %DynamicObject) As %String
{
    Set id = entry.%Get("warehouseId"), source = entry.%Get("source"), url = entry.%Get("sourceUrl")
    If entry.%GetTypeOf("warehouseId")'="string" Quit "invalid_warehouse"
    If id=""!($Length(id)>80) Quit "invalid_warehouse"
    If (source'="nws")&&(source'="contest-replay") Quit "invalid_source"
    Set prefix = "https://api.weather.gov/gridpoints/"
    If source="nws",$Extract(url,1,$Length(prefix))'=prefix Quit "invalid_source_url"
    If source="contest-replay",url'="" Quit "invalid_source_url"
    If $Length(url)>200 Quit "invalid_source_url"

    Set invalidTime = 0
    For key = "issuedAtUtc", "periodStartUtc", "periodEndUtc" {
        Set timestamp = entry.%Get(key)
        If entry.%GetTypeOf(key)'="string"!(timestamp'?4N1"-"2N1"-"2N1" "2N1":"2N1":"2N) {
            Set invalidTime = 1
            Quit
        }
        If $$$ISERR(##class(%TimeStamp).IsValid(timestamp)) {
            Set invalidTime = 1
            Quit
        }
    }
    If invalidTime Quit "invalid_timestamp"
    If entry.%Get("periodEndUtc")']entry.%Get("periodStartUtc") Quit "invalid_period"
    If entry.%GetTypeOf("relativeHumidity")'="number" Quit "invalid_humidity"
    Set percent = entry.%Get("relativeHumidity")
    If (percent<0)!(percent>100) Quit "invalid_humidity"
    Quit ""
}

ClassMethod Store(entry As %DynamicObject, Output result As %DynamicObject) As %Status
{
    Set id = entry.warehouseId, source = entry.source, starts = entry.periodStartUtc
    Set reading = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Location WHERE uid = ? AND type = 'Warehouse'", id)
    If reading.%SQLCODE < 0 Quit $$$ERROR($$$GeneralError, reading.%Message)
    If 'reading.%Next() {
        Set result = {"error":"unknown_warehouse"}
        Quit $$$OK
    }

    Lock +^CrunchCoForecastLock(id,source,starts):5
    If '$Test Quit $$$ERROR($$$GeneralError, "Forecast import lock timed out")
    TStart
    Try {
        Set forecast = ..PeriodKeyOpen(id, source, starts)
        Set created = '$IsObject(forecast)
        If created {
            Set forecast = ..%New()
            Set forecast.WarehouseId = id, forecast.WeatherSource = source, forecast.StartsAtUtc = starts
        }
        If created!(entry.issuedAtUtc]forecast.IssuedAtUtc) {
            Set forecast.SourceUrl = entry.%Get("sourceUrl"), forecast.IssuedAtUtc = entry.issuedAtUtc
            Set forecast.EndsAtUtc = entry.periodEndUtc, forecast.RelativeHumidity = entry.relativeHumidity
            If forecast.RelativeHumidity >= ..#ALERTTHRESHOLD, forecast.IssueUid = "" {
                Set issue = ##class(SC.Data.Issue).%New()
                Set issue.uid = $SYSTEM.Util.CreateGUID(), issue.status = "open", issue.severity = 2
                Set issue.source = "CrunchCo-" _ source, issue.issueCategory = "WarehouseHumidity"
                Set issue.impactedObjectId = id, issue.impactedObjectType = "Location"
                Set issue.triggerType = "externalEvent", issue.triggerObjectId = id
                Set issue.description = "Outdoor humidity forecast of " _ forecast.RelativeHumidity _ "% at " _ id _ " for " _ starts _ " UTC. Check indoor conditions."
                If source = "contest-replay" Set issue.description = "Synthetic replay: " _ issue.description
                Set details = {"sourceUrl":(forecast.SourceUrl),"issuedAtUtc":(forecast.IssuedAtUtc),"periodStartUtc":(starts),"periodEndUtc":(forecast.EndsAtUtc),"relativeHumidity":(forecast.RelativeHumidity)}
                Set issue.issueData = details.%ToJSON()
                $$$ThrowOnError(issue.%Save())
                Set forecast.IssueUid = issue.uid
            }
            $$$ThrowOnError(forecast.%Save())
        }
        Set result = {"warehouseId":(id),"source":(source),"periodStartUtc":(starts),"issuedAtUtc":(forecast.IssuedAtUtc),"issueUid":(forecast.IssueUid)}
        Do result.%Set("relativeHumidity", forecast.RelativeHumidity, "number")
        Do result.%Set("thresholdPercent", ..#ALERTTHRESHOLD, "number")
        Do result.%Set("created", created, "boolean")
        TCommit
        Set sc = $$$OK
    } Catch error {
        TRollback 1
        Set sc = error.AsStatus()
    }
    Lock -^CrunchCoForecastLock(id,source,starts)
    Quit sc
}

}
