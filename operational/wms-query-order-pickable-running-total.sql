/*
Title: Pickable Order Determination (Running Total + Zone Match)
Purpose: Identify whether an order is fully pickable based on available inventory and zone constraints.
Context: Need to know if inventory suffices for all lines and whether lines can be fulfilled within “full order zones.”
Approach (high level): Compute available inventory per item/location; use windowed running totals to compare against demand; derive zone match indicators.
Key techniques showcased: Window functions (running totals); zone/group logic; operational feasibility checks in SQL.
Notes on sanitization: Table/column names generalized.
*/


;WITH rowDetails as (
		SELECT l.order_id
			,l.status
			,l.item_id
			,row_number() OVER (PARTITION BY l.item_id ORDER BY m.item_number) as seq_item_number
			,m.item_number
			,row_number() OVER (PARTITION BY l.order_id, l.item_id ORDER BY m.item_number) as seq_items
			,m.category as item_category
			,row_number() OVER (PARTITION BY l.order_id, m.category ORDER BY m.category) as seq_item_categories
			,m.item_description
			,b.name as bin_name
			,CASE WHEN b.pick_sequence < 0 THEN 0 ELSE b.pick_sequence END as pick_sequence
			,CASE WHEN l.Status = 'open' THEN
									CASE WHEN b.name = 'UNKNOWN' THEN 'Unknown'
										WHEN b.name IS NULL THEN 'Not Allocated'
										WHEN z.name IS NULL THEN 'No Zone'
										ELSE z.name END
									ELSE NULL END as zone_name
							,CASE WHEN l.Status NOT IN (2,3) THEN
									CASE WHEN b.name = 'UNKNOWN' THEN '002' --Unknown
										WHEN b.name IS NULL THEN '001' --Not Alloated
										WHEN z.name IS NULL THEN '003'-- No Zone
										ELSE z.name END
									ELSE NULL END as zone_name_sort
							,row_number() OVER (PARTITION BY l.order_id,  CASE WHEN l.Status ='open' THEN
																					CASE WHEN b.name = 'UNKNOWN' THEN 'Unknown'
																						WHEN b.name IS NULL THEN 'Not Allocated'
																						WHEN z.name IS NULL THEN 'No Zone'
																						ELSE z.name END 
																					ELSE NULL END
														ORDER BY CASE WHEN b.name = 'UNKNOWN' THEN '002' --Unknown
																	WHEN b.name IS NULL THEN '001' --Not Alloated
																	WHEN z.name IS NULL THEN '003'-- No Zone
																	ELSE z.name END) 
									as seq_zones
			,l.quantity
			,Sum(l.quantity) OVER (PARTITION BY l.item_id ORDER BY o.ship_by_date,l.id) as running_total
			,i.pickQty
			,i.batchedQty
			,i.backQty
			,i.availQty
			,CASE WHEN i.item_id IS NULL THEN 'OOS' 
				WHEN i.availQty - Sum(l.quantity) OVER (PARTITION BY l.item_id ORDER BY o.ship_by_date,l.id) >= 0 THEN 'CanPick' 
				WHEN i.availQty + i.backQty - Sum(l.quantity) OVER (PARTITION BY l.item_id ORDER BY o.ship_by_date,l.id) >= 0 THEN 'InStock'
				ELSE 'LowStock' END as pickable
			,l.quantity * COALESCE(m.cube,0) as line_cube
			,l.quantity * COALESCE(m.weight,0) as line_weight
		FROM dbo.lines l
			INNER JOIN dbo.orders o ON l.order_id = o.Id
			LEFT JOIN dbo.items m ON l.item_id = m.Id
			LEFT JOIN dbo.bins b ON l.pick_from_id = b.Id
			LEFT JOIN dbo.zones z ON b.zone_id = z.Id

			LEFT JOIN ( SELECT availInv.item_id
							,COALESCE(availInv.pickQty,0) as pickQty
							,COALESCE(availInv.backQty,0) as backQty
							,COALESCE(allocInv.batchedQty,0) as batchedQty
							,COALESCE(availInv.pickQty,0) - COALESCE(allocInv.batchedQty,0) as availQty 
						FROM 
						(
							SELECT i.item_id
								,COALESCE(Sum(CASE WHEN z.EnableReplenishment = 1 OR z.Id IS NULL THEN i.Quantity ELSE 0 END),0) as pickQty
								,COALESCE(Sum(CASE WHEN z.EnableReplenishment = 1 OR z.Id IS NULL THEN 0 ELSE i.Quantity END),0) as backQty
							FROM dbo.inventories i 
								INNER JOIN dbo.items m ON i.item_id = m.Id
								INNER JOIN dbo.bins b ON i.bin_id = b.Id
								LEFT JOIN dbo.zones z ON b.zone_id = z.Id 
								,AppSettings a
							WHERE b.LocType <> 5
							GROUP BY i.item_id
						) availInv
						LEFT JOIN
						(
							SELECT item_id, Sum(quantity) as batchedQty
							FROM dbo.lines l
								INNER JOIN dbo.orders o ON l.order_id = o.Id
							WHERE l.status IN ('open','inprocess') AND o.batch_id IS NOT NULL
							GROUP BY item_id
						) allocInv ON availInv.item_id = allocInv.item_id
					) i ON i.item_id = l.item_id
		WHERE l.status IN ('open','inprocess')
	)
	,zoneItems as (
		SELECT DISTINCT z.name as zone_name
			, i.item_id
		FROM dbo.zones z
			INNER JOIN dbo.bins b ON z.id = b.zone_id
			INNER JOIN dbo.inventories i ON b.Id = i.bin_id
		WHERE z.full_order_zone = 1
	)
	,zoneMatch as (
		SELECT d.order_id
			,zi.zone_name
			,Count(*) as line_count
		FROM rowDetails d
			INNER JOIN zoneItems zi ON d.item_id = zi.item_id
		WHERE d.status = 'open'
		GROUP BY d.order_id, zi.zone_name
	)
	,rowSummary as (

		SELECT order_id
			,STRING_AGG(CASE WHEN seq_Items = 1 THEN Convert(varchar(max),item_number) END,', ') WITHIN GROUP (ORDER BY pick_sequence) as item_numbers
			,Min(item_description) as item_descriptions
			,STRING_AGG(CASE WHEN seq_item_categories = 1 THEN Convert(varchar(max),item_category) END,', ') as item_categories
			,STRING_AGG(Convert(varchar(max),bin_name),', ') as bins
			,Min(pick_sequence) as pick_sequence
			,Max(pick_sequence) - Min(pick_sequence) as pick_sequence_magnitude
			,STRING_AGG(CASE WHEN seq_Zones = 1 THEN zone_name END,', ') as allocated_zones
			,Sum(quantity) as total_quantity
			,Sum(line_cube) as total_cube
			,Sum(line_weight) as total_weight
			,Count(*) as line_count
			,Count(DISTINCT item_id) as item_count
			,CAST((CAST(Sum(CASE WHEN pickable = 'CanPick' THEN 1 ELSE 0 END) AS DECIMAL(5,2)) / CAST(Count(*) AS DECIMAL(5,2)))*100 AS INT) as percent_pickable
			,STRING_AGG(CASE WHEN pickable = 'OOS' OR pickable = 'Low' THEN item_number END,', ') AS oos_items
			,STRING_AGG(CASE WHEN pickable = 'InStock' THEN item_number END,', ') AS replen_items
			,Sum(Case When pickable = 'OOS' THEN 1 ELSE 0 END) AS oos_count
		FROM rowDetails
		GROUP BY order_id
	)
	,zoneEligibility as (
		SELECT o.order_id, STRING_AGG(m.zone_name,',') as eligible_zones
		FROM rowSummary o
			INNER JOIN zoneMatch m ON o.order_id = m.order_id AND o.line_count = m.line_count
		GROUP BY o.order_id
	)
SELECT s.order_id
	,s.item_numbers
	,CASE WHEN s.item_count = 1 THEN s.item_descriptions ELSE '(Multiple)' END as item_descriptions
	,s.item_categories
	,CASE WHEN s.item_count = 1 THEN s.bins ELSE '(Multiple)' END as pick_bins
	,s.pick_sequence
	,s.pick_sequence_magnitude
	,CASE WHEN s.allocated_zones = 'UNKNOWN' THEN 'All Unknown' ELSE s.allocated_zones END as allocated_zones
	,s.total_quantity
	,s.total_cube
	,s.total_weight
	,s.line_count
	,s.item_count
	,s.percent_pickable
	,s.oos_items
	,s.replen_items
	,z.eligible_zones
FROM rowSummary s
	LEFT JOIN zoneEligibility z ON s.order_id = z.order_id
	


