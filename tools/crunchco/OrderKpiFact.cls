Class CrunchCo.OrderKpiFact Extends %Persistent
{

Property OrderId As %String(MAXLEN = 80) [ Required ];
Property SupplierId As %String(MAXLEN = 80) [ Required ];
Property DeliveryStatus As %String(MAXLEN = 20) [ Required ];

Index OrderKey On OrderId [ Unique ];

/// Replace only the derived cube facts. Orders and receipts remain in native SCO tables.
ClassMethod Refresh() As %Status
{
    TStart
    &sql(DELETE FROM CrunchCo.OrderKpiFact)
    If SQLCODE < 0 {
        TRollback 1
        Quit $SYSTEM.Status.Error(5001, %msg)
    }
    &sql(INSERT INTO CrunchCo.OrderKpiFact (OrderId, SupplierId, DeliveryStatus)
        SELECT orderId, supplierId,
               CASE WHEN activeLineCount = 0 THEN 'NoActiveLines'
                    WHEN completeLineCount < activeLineCount AND dueDate <= CAST('2026-12-11' AS DATE) THEN 'Overdue'
                    WHEN completeLineCount < activeLineCount THEN 'Open'
                    WHEN dueDate IS NULL THEN 'MissingDueDate'
                    WHEN completedDate <= dueDate THEN 'OnTime'
                    ELSE 'Late' END
        FROM CrunchCo.OrderCompletion)
    If SQLCODE < 0 {
        TRollback 1
        Quit $SYSTEM.Status.Error(5001, %msg)
    }
    TCommit
    Quit 1
}

}
