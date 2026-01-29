/*
Title: Average Inventory (Snapshot-to-Snapshot)
Purpose: Calculate average inventory between two inventory snapshots using the financial method: (start + end) / 2.
Context: Provide a repeatable “average inventory” measure without needing every point-in-time reading between dates.
Approach (high level): Select start and end snapshots and compute the average at the grain used by the fact.
Key techniques showcased: Inline TVF pattern; date-bound snapshot logic; warehouse fact modeling.
Notes on sanitization: Table/column names generalized.
*/


DROP FUNCTION IF EXISTS [dw].[fact_AverageInventory]
go

CREATE FUNCTION [dw].[fact_AverageInventory] (
	@startDate datetime
	,@endDate datetime
)
RETURNS TABLE
AS
RETURN
/*
Uses the "financial" version of Average Inventory which is:  (Start Inventory + End Inventory) / 2

Example use of this function.
By providing (Null,Null), it pulls an average inventory from yesterday to the first of the current month

SELECT *
FROM dw.fact_AverageInventory(NULL,NULL)

Dates are expected to be passed to the function without a time component.  Snapshots are taken early morning
Finding the next snapshot AFTER the end date would result in 2020-01-01 passed into the function finding 2020-01-01T02:00:00
*/

With defaults as (
	SELECT COALESCE(@startDate, DATEADD(month, DATEDIFF(month, 0, GetDate()), 0)) as startDate
		,COALESCE(@endDate, DATEADD(day,-1,GetDate()) as endDate
)
,firstKeys as (
	--This selects the completed snapshot that occured just AFTER the given start date
	SELECT  Min(snapshot_key) as firstKey, Min(SnapshotDateKey) as firstDateKey FROM dw.dim_Snapshots WHERE snapshot_date_local > (SELECT startDate FROM defaults)
)
,lastKeys as(
	--This selects the completed snapshot that occured just AFTER the given end date
	SELECT Min(snapshot_key) as lastKey, Min(SnapshotDateKey) as lastDateKey FROM dw.dim_Snapshots WHERE snapshot_date_local > (SELECT endDate FROM defaults)
)
,firstSnapshot as (
	SELECT s1.site_code
		,s1.item_key
		,s.snapshot_date_local
		,COALESCE(Sum(s1.qty_onHand),0) as qty_onHand
		,COALESCE(Sum(s1.qty_hold),0) as qty_hold
		,COALESCE(Sum(s1.qty_committed),0) as qty_committed
		,COALESCE(Sum(s1.qty_received),0) as qty_received
		,COALESCE(Sum(s1.qty_expected),0) as qty_expected
		,COALESCE(Sum(s1.qty_total),0) as qty_total
		,COALESCE(Sum(s1.qty_available),0) as qty_available
	FROM dw.fact_Inventory s1
		INNER JOIN dw.dim_Snapshots s ON s1.snapshot_key = s.snapshot_key AND s.snapshot_key = (SELECT firstKey FROM firstKeys)
	GROUP BY s1.site_code
		,s1.item_key
		,s.snapshot_date_local
)
,lastSnapshot as (
	SELECT s1.site_code
		,s1.item_key
		,s.snapshot_date_local
		,COALESCE(Sum(s1.qty_onHand),0) as qty_onHand
		,COALESCE(Sum(s1.qty_hold),0) as qty_hold
		,COALESCE(Sum(s1.qty_committed),0) as qty_committed
		,COALESCE(Sum(s1.qty_received),0) as qty_received
		,COALESCE(Sum(s1.qty_expected),0) as qty_expected
		,COALESCE(Sum(s1.qty_total),0) as qty_total
		,COALESCE(Sum(s1.qty_available),0) as qty_available
	FROM dw.fact_Inventory s1
		INNER JOIN dw.dim_Snapshots s ON s1.snapshot_key = s.snapshot_key AND s.snapshot_key = (SELECT lastKey FROM lastKeys)
	GROUP BY s1.site_code
		,s1.item_key
		,s.snapshot_date_local
)
,summaryTransactions as (
	SELECT f.site_code, f.item_key, Sum(f.Quantity) as PickedQty
	FROM dw.fact_OrderLineOperation f
	WHERE RecordTypeKey = 1
		AND DateKey >= (SELECT firstDateKey FROM firstKeys) AND DateKey < (SELECT lastDateKey FROM lastKeys)
	GROUP BY f.site_code, f.item_key
)
,averages as (
	SELECT COALESCE(s1.site_code, s2.site_code) as site_code
		,COALESCE(s1.item_key,s2.item_key) as item_key
		,COALESCE(t.PickedQty,0) AS Picked_Qty_Total
		,(COALESCE(s1.qty_onHand,0) + COALESCE(s2.qty_onHand,0))/2 as Average_Qty_OnHand
		,(COALESCE(s1.qty_available,0) + COALESCE(s2.qty_available,0))/2 as Average_Qty_Available
		,(COALESCE(s1.qty_total,0) + COALESCE(s2.qty_total,0))/2 as Average_Qty_Total
		,COALESCE(s2.qty_available,0) / COALESCE(nullif((Coalesce(t.pickedQty,0) / COALESCE(NULLIF(datediff(DAY,s1.snapshot_date_local,s2.snapshot_date_local),0),1)),0),1) as Ending_Days_On_Hand
		,s2.qty_expected as Ending_Qty_Expected
		,s2.qty_total as Ending_qty_total
	FROM firstSnapshot s1
		FULL OUTER JOIN lastSnapshot s2 ON s1.item_key = s2.item_key AND s1.site_code = s2.site_code 
		LEFT JOIN summaryTransactions t ON t.item_key = COALESCE(s1.item_key,s2.item_key) AND t.site_code = COALESCE(s1.site_code, s2.site_code)
)
,allQty as (
	SELECT s1.site_code
		,s1.item_key
		,s1.snapshot_date_local
		,s1.qty_onHand 
		,s1.qty_hold 
		,s1.qty_committed
		,s1.qty_received
		,s1.qty_available
		,s1.qty_total
		,'Starting Inventory' as recordType
	FROM firstSnapshot s1
	UNION 
	SELECT s2.site_code
		,s2.item_key
		,s2.snapshot_date_local
		,s2.qty_onHand 
		,s2.qty_hold 
		,s2.qty_committed
		,s2.qty_received
		,s2.qty_available
		,s2.qty_total
		,'Ending Inventory' as recordType
	FROM lastSnapshot s2
	UNION
	SELECT a.site_code
		,a.item_key
		,NULL as snapshot_date_local
		,a.Average_Qty_OnHand as Qty_OnHand
		,NULL as Qty_Hold
		,NULL as Qty_Committed
		,NULL Qty_Received
		,a.Average_Qty_Available as Qty_Available
		,a.Average_Qty_Total as Qty_Total
		,'Average Inventory' as recordType
	FROM averages a
)

SELECT a.site_code
	,a.item_key
	,a.Picked_Qty_Total
	,a.Ending_Days_On_Hand
	,a.Ending_Qty_Expected
	,a.Ending_qty_total
	,u.snapshot_date_local
	,u.qty_onHand 
	,u.qty_hold 
	,u.qty_committed
	,u.qty_received
	,u.qty_available
	,u.qty_total
	,u.recordType
FROM averages a
	LEFT JOIN allQty as u ON a.item_key = u.item_key AND a.site_code = u.site_code


GO