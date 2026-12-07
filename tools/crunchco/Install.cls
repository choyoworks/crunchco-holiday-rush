Include %occStatus

Class CrunchCo.Install
{

/// Install the application in the current SCO namespace after loading its fixtures.
ClassMethod Configure(directory As %String) As %Status
{
    Set sc = $$$OK
    Try {
        $$$ThrowOnError(..LoadViews(directory _ "/supplier_kpi.sql"))
        For file = "HumidityForecast", "OrderKpiFact", "SupplierOrderCube", "HumidityRiskCube", "Dashboard", "InventoryREST" {
            $$$ThrowOnError($SYSTEM.OBJ.Load(directory _ "/" _ file _ ".cls", "ck"))
        }
        $$$ThrowOnError(##class(CrunchCo.OrderKpiFact).Refresh())
        $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("CrunchCoSupplierOrderCube", 0))
        $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("CrunchCoHumidityRiskCube", 0))
        $$$ThrowOnError(..LoadKPI(directory _ "/supplier-order-kpi.json", "CrunchCoSupplierOnTimeOrders"))
        $$$ThrowOnError(..LoadKPI(directory _ "/humidity-risk-kpi.json", "CrunchCoWarehouseHumidityRisk"))
    } Catch error {
        Set sc = error.AsStatus()
    }
    Quit sc
}

ClassMethod LoadViews(filename As %String) As %Status [ Private ]
{
    Set stream = ##class(%Stream.FileCharacter).%New()
    Set stream.LineTerminator = $Char(13, 10)
    Set sc = stream.LinkToFile(filename)
    If $$$ISERR(sc) Quit sc

    // The bundled static SQL has one statement terminator at the end of a line.
    Set sql = "", sc = $$$OK
    While 'stream.AtEnd {
        Set line = $ZStrip(stream.ReadLine(), "<>W")
        If (line = "")!($Extract(line, 1, 2) = "--") Continue
        If $Extract(line, *) '= ";" {
            Set sql = sql _ " " _ line
            Continue
        }
        Set result = ##class(%SQL.Statement).%ExecDirect(, sql _ " " _ $Extract(line, 1, *-1))
        If result.%SQLCODE < 0 {
            Set sc = $$$ERROR($$$GeneralError, result.%Message)
            Quit
        }
        Set sql = ""
    }
    If $$$ISOK(sc), sql '= "" Quit $$$ERROR($$$GeneralError, "Unterminated statement in supplier_kpi.sql")
    Quit sc
}

ClassMethod LoadKPI(filename As %String, name As %String) As %Status [ Private ]
{
    Set current = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM SC_Core_Analytics_KPI.KpiDefinition WHERE Name = ?", name)
    If current.%SQLCODE < 0 Quit $$$ERROR($$$GeneralError, current.%Message)
    If current.%Next() Quit $$$OK

    Set stream = ##class(%Stream.FileCharacter).%New()
    Set sc = stream.LinkToFile(filename)
    If $$$ISERR(sc) Quit sc
    Set kpi = ##class(SC.Core.Analytics.KPI.KpiDefinition).%New()
    Set sc = kpi.%JSONImport(stream)
    If $$$ISERR(sc) Quit sc
    If kpi.name '= name Quit $$$ERROR($$$GeneralError, "Unexpected KPI name in package")
    Quit kpi.%Save()
}

}
