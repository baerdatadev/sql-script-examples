/*
Title: Combined Inventory View (Static + In-Process)
Purpose: Present a unified inventory view combining on-shelf inventory with in-process/allocated quantities tied to operational objects.
Context: Operational inventory exists in multiple states (allocated, picked, containerized); reporting needs a consolidated view.
Approach (high level): Derive operational states in CTEs (allocated/picked/etc) and union/merge into one consumable view.
Key techniques showcased: CTE composition; normalization of multiple inventory states; reporting-friendly view design.
Notes on sanitization: Table/column names generalized.
*/
CREATE VIEW dbo.all_inventory_view
AS 
WITH allocated as (
		SELECT l.item_id
			,l.pick_from_id
			,Sum(CAST(quantity AS numeric(10, 2)) * CASE l.units_code WHEN 'C' THEN im.case_quantity ELSE 1 END) AS allocated_qty
		FROM lines l 
			INNER JOIN items im ON im.id = l.item_id
		WHERE  (l.pick_from_id IS NOT NULL) AND (l.Status in ('open','inprocess'))
		GROUP BY pick_from_id, item_id
),
picked_items as (
	SELECT l.item_id
		,l.container_id
		,c.name as container_name
		,Sum(lp.quantity) as qty_picked
		,Min(lp.picked_date) as first_picked_date
		,Max(lp.picked_date) as latest_picked_date
	FROM dbo.lines l
		INNER JOIN dbo.lines_picks lp ON lp.line_id = d.Id
		INNER JOIN dbo.orders h ON d.order_id = h.Id
		INNER JOIN dbo.containers c on d.container_id = c.Id
	GROUP BY d.item_id, d.container_id, c.name, h.AreaId
),
received_items as (
	SELECT d.item_id
		,r.container_id
		,c.name as container_name
		,Sum(r.qty_received - COALESCE(r.qty_completed,0)) as qty_received
		,Min(r.recieved_date) first_recieved_date
		,Max(r.recieved_date) latest_recieved_date
	FROM dbo.polines_receipts r
		INNER JOIN dbo.polines d ON r.poline_id = d.Id
		INNER JOIN dbo.pos h ON d.po_id = h.Id
		LEFT JOIN dbo.containers c ON r.container_id = c.Id
	WHERE r.status = 'received'
		AND h.status <> 'closed'
	GROUP BY d.item_id, r.container_id,c.name
),
allInventory as (
	SELECT iv.item_id
		,iv.bin_id
		,iv.quantity
		,iv.created_date
		,iv.updated_date
		,iv.user_id
		,COALESCE(alloc.allocated_qty,0) AS allocated_qty
		,NULL as bin_type
		,NULL AS bin_name
	FROM dbo.inventory AS iv
		LEFT OUTER JOIN allocated as alloc ON iv.item_id = alloc.item_id AND iv.bin_id = alloc.pick_from_id
		LEFT OUTER JOIN dbo.Lots AS lot ON iv.LotId = lot.Id
	UNION
	SELECT iv.item_id
		,Null as bin_id
		,iv.qty_picked as quantity
		,iv.first_picked_date as created_date
		,iv.latest_picked_date as updated_date
		,NULL user_id
		,iv.qty_picked AS allocated_qty
		,'inprocess_pick' as bin_type
		,iv.container_name AS bin_name
	FROM picked_items AS iv
	UNION
	SELECT iv.item_id
		,Null as bin_id
		,iv.qty_received as quantity
		,iv.first_recieved_date as created_date
		,iv.latest_recieved_date as updated_date
		,NULL user_id
		,0 AS allocated_qty
		,'inprocess_receive' as bin_type
		,iv.container_name AS bin_name
	FROM received_items AS iv
)
SELECT im.name as item_name
	, im.description as item_description
	, COALESCE(iv.bin_name,b.name) AS bin_name
	, Coalesce(iv.bin_type,b.type) as bin_type
	, iv.quantity
	, iv.created_date
	, iv.updated_date
	, u.name as user_name
	, b.pick_sequence as bin_pick_sequence
	, pickZ.Name AS bin_pick_zone
	, putZ.Name AS item_putaway_zone
	, im.pickface_max
	, im.pickface_min
	, im.weight as item_weight
	, im.cube as item_cube
	, im.category
    , im.subcategory						   							  
	, im.custom_1
	, im.custom_2
	, im.custom_3
	, im.custom_4
	, b.row
	, b.bay
	, b.tier
	, b.slot
	, COALESCE(iv.allocated_qty,0) AS allocated_qty
	, COALESCE(im.cost,0) as unit_cost
	, COALESCE(im.msrp,0) as msrp
	, (COALESCE(im.cost,0) * iv.quantity) as onhand_value
FROM   allInventory AS iv 
	INNER JOIN dbo.items AS im ON im.Id = iv.item_id
	LEFT OUTER JOIN dbo.bins AS b ON b.Id = iv.bin_id
	LEFT OUTER JOIN dbo.users AS u ON u.Id = iv.user_id
	LEFT OUTER JOIN dbo.zones AS pickZ ON pickZ.Id = b.pick_zone_id
	LEFT OUTER JOIN dbo.zones AS putZ ON putZ.Id = im.putaway_zone_id
	
