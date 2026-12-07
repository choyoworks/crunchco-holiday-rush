-- The pinned contest snapshot ends at local warehouse midnight after Dec 11.
CREATE OR REPLACE VIEW CrunchCo.ReceiptProgress AS
SELECT l.uid AS orderLineId,
       s.deliveredDateTime AS arrival,
       l.quantity AS ordered,
       SUM(sl.quantityShipped) OVER (
           PARTITION BY l.uid ORDER BY s.deliveredDateTime, sl.uid ROWS UNBOUNDED PRECEDING
       ) AS received
FROM SC_Data.SupplyShipmentLine sl
JOIN SC_Data.SupplyShipment s ON s.uid = sl.supplyShipmentId
JOIN SC_Data.PurchaseOrderLine l ON l.uid = sl.purchaseOrderLineId
JOIN SC_Data.PurchaseOrder o ON o.uid = l.purchaseOrderId
WHERE s.status = 'Delivered'
  AND s.deliveredDateTime < '2026-12-12 00:00:00'
  AND sl.quantityShipped > 0
  AND sl.purchaseOrderId = l.purchaseOrderId
  AND sl.productId = l.productId
  AND sl.unitOfMeasure = l.unitOfMeasure
  AND s.supplierId = o.supplierId
  AND s.destinationLocationId = o.shipToLocationId;

CREATE OR REPLACE VIEW CrunchCo.LineCompletion AS
SELECT orderLineId, MIN(arrival) AS completedAt
FROM CrunchCo.ReceiptProgress
WHERE received >= ordered
GROUP BY orderLineId;

CREATE OR REPLACE VIEW CrunchCo.OrderCompletion AS
SELECT o.uid AS orderId, o.supplierId, CAST(o.requestedDeliveryDate AS DATE) AS dueDate,
       COUNT(l.uid) AS activeLineCount,
       COUNT(c.completedAt) AS completeLineCount,
       CAST(MAX(c.completedAt) AS DATE) AS completedDate
FROM SC_Data.PurchaseOrder o
LEFT JOIN SC_Data.PurchaseOrderLine l
  ON l.purchaseOrderId = o.uid AND l.status = 'Active' AND l.quantity > 0
LEFT JOIN CrunchCo.LineCompletion c ON c.orderLineId = l.uid
WHERE o.orderPlacedDate < '2026-12-12 00:00:00'
  AND o.orderStatus NOT IN ('Cancelled','Canceled')
GROUP BY o.uid, o.supplierId, o.requestedDeliveryDate;

CREATE OR REPLACE VIEW CrunchCo.SupplierOrderPerformance AS
SELECT p.uid AS supplierId, p.name AS supplierName,
       SUM(CASE WHEN o.activeLineCount > 0 AND o.completeLineCount = o.activeLineCount AND o.completedDate <= o.dueDate THEN 1 ELSE 0 END) AS ordersOnTime,
       SUM(CASE WHEN o.activeLineCount > 0 AND o.completeLineCount = o.activeLineCount AND o.completedDate > o.dueDate THEN 1 ELSE 0 END) AS ordersLate,
       SUM(CASE WHEN o.completeLineCount < o.activeLineCount AND o.dueDate <= CAST('2026-12-11' AS DATE) THEN 1 ELSE 0 END) AS openOverdue,
       SUM(CASE WHEN o.completeLineCount < o.activeLineCount AND o.dueDate > CAST('2026-12-11' AS DATE) THEN 1 ELSE 0 END) AS openNotDue,
       SUM(CASE WHEN o.activeLineCount = 0 THEN 1 ELSE 0 END) AS noActiveLines
FROM SC_Data.Supplier p
LEFT JOIN CrunchCo.OrderCompletion o ON p.uid = o.supplierId
GROUP BY p.uid, p.name;

CREATE OR REPLACE VIEW CrunchCo.SupplierShipmentPerformance AS
SELECT p.uid AS supplierId,
       SUM(CASE WHEN s.deliveredDateTime <= s.committedTimeOfArrival THEN 1 ELSE 0 END) AS shipmentsOnTime,
       SUM(CASE WHEN s.deliveredDateTime > s.committedTimeOfArrival THEN 1 ELSE 0 END) AS shipmentsLate,
       SUM(CASE WHEN s.uid IS NOT NULL AND s.committedTimeOfArrival IS NULL THEN 1 ELSE 0 END) AS shipmentsWithoutCommitment
FROM SC_Data.Supplier p
LEFT JOIN SC_Data.SupplyShipment s ON s.supplierId = p.uid
  AND s.status = 'Delivered' AND s.deliveredDateTime < '2026-12-12 00:00:00'
GROUP BY p.uid;
