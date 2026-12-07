Include %occStatus

Class CrunchCo.SupplierFixture
{

/// Load the pinned contest fixture into empty native SCO order and shipment tables.
ClassMethod Load(filename As %String) As %Status
{
    Quit ..LoadTables(filename, $ListBuild("Supplier","PurchaseOrder","PurchaseOrderLine","SupplyShipment","SupplyShipmentLine"))
}

/// Load inventory and supplier data together into a fresh contest instance.
ClassMethod LoadAll(filename As %String) As %Status
{
    Quit ..LoadTables(filename, $ListBuild("Location","Product","ProductInventory","Supplier","PurchaseOrder","PurchaseOrderLine","SupplyShipment","SupplyShipmentLine"))
}

ClassMethod LoadTables(filename As %String, tables As %List) As %Status [ Private ]
{
    Set stream = ##class(%Stream.FileCharacter).%New()
    Set sc = stream.LinkToFile(filename)
    If $$$ISERR(sc) Quit sc

    TStart
    Try {
        Set fixture = ##class(%DynamicObject).%FromJSON(stream)
        Set tableIndex = 0
        While $ListNext(tables, tableIndex, table) {
            Set source = fixture.%Get(table)
            Set present = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid FROM SC_Data." _ table)
            If present.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$GeneralError, present.%Message))
            If present.%Next() $$$ThrowStatus($$$ERROR($$$GeneralError, table _ " must be empty"))

            Set columns = source.columns, names = "", markers = ""
            For column = 0:1:(columns.%Size() - 1) {
                Set name = columns.%Get(column)
                If name'?1A.AN $$$ThrowStatus($$$ERROR($$$GeneralError, "Invalid SCO column name"))
                Set names = names _ $Select(column:", ", 1:"") _ name
                Set markers = markers _ $Select(column:", ?", 1:"?")
            }

            Set statement = ##class(%SQL.Statement).%New()
            $$$ThrowOnError(statement.%Prepare("INSERT INTO SC_Data." _ table _ " (" _ names _ ") VALUES (" _ markers _ ")"))
            Set rows = source.rows
            For rowIndex = 0:1:(rows.%Size() - 1) {
                Set row = rows.%Get(rowIndex)
                Kill args
                Set args = columns.%Size()
                For pos = 1:1:args {
                    Set args(pos) = row.%Get(pos - 1)
                }
                Set result = statement.%Execute(args...)
                If result.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$GeneralError, table _ ": " _ result.%Message))
            }
        }
        TCommit
    } Catch error {
        TRollback 1
        Set sc = error.AsStatus()
    }
    Quit sc
}

}
