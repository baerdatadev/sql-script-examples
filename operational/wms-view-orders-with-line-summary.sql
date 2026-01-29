/*
Title: Orders View with Line-Level Summary (APPLY + TVF)
Purpose: Provide order-level fields plus aggregated line details (items, resources, containers, zones) efficiently.
Context: Aggregating all lines globally is expensive; performance improves when summarizing only for relevant orders.
Approach (high level): Inline TVF summarizes lines for a given entity/order; view uses OUTER APPLY to attach summaries.
Key techniques showcased: OUTER APPLY with TVF for performance; window functions to simulate DISTINCT STRING_AGG; reporting view design.
Notes on sanitization: Table/column names generalized.
*/


DROP FUNCTION IF EXISTS dbo.fn_entity_line_summary
GO

CREATE FUNCTION [dbo].[fn_entity_line_summary](@entityId as Int)
RETURNS TABLE
AS 
RETURN (
	WITH line_summary as (
		SELECT o.order_id
			,o.item_id
			,d.name as resource_name
			,row_number() OVER (PARTITION BY o.order_id, o.resource_id ORDER BY d.name) as seq_resource
			,c.name as container_id
			,row_number() OVER (PARTITION BY o.order_id, o.CurrentContainerId ORDER BY c.name) as seq_container
			,m.name as item_name
			,m.description as item_description
			,row_number() OVER (PARTITION BY o.order_id, o.item_id ORDER BY m.name) as seq_items
			,CASE WHEN o.Status NOT IN (@closed,@cancelled) THEN
					CASE WHEN l.name = 'NONE' THEN 'Unknown'
						WHEN l.name IS NULL THEN 'No Locations'
						WHEN z.name IS NULL THEN 'No Zone'
						ELSE z.name END
					ELSE NULL END as zone_name
			,CASE WHEN o.status NOT IN (@closed,@cancelled) THEN
					-- Adding '001, etc. as the sort value puts the 3 exception cases at the top of the list
					CASE WHEN l.name = 'UNKNOWN' THEN '002' --Unknown
						WHEN l.name IS NULL THEN '001' --Not Alloated
						WHEN z.name IS NULL THEN '003'-- No Zone
						ELSE z.name END
					ELSE NULL END as zone_sort
			,row_number() OVER (PARTITION BY o.order_id,  CASE WHEN o.Status NOT IN (@closed,@cancelled) THEN
																	CASE WHEN l.name = 'NONE' THEN 'Unknown'
																		WHEN l.name IS NULL THEN 'No Locations'
																		WHEN z.name IS NULL THEN 'No Zone'
																		ELSE z.name END 
																	ELSE NULL END
										-- Adding '001, etc. as the sort value puts the 3 exception cases at the top of the list
										ORDER BY CASE WHEN l.name = 'UNKNOWN' THEN '002' --Unknown
													WHEN l.name IS NULL THEN '001' --Not Alloated
													WHEN z.name IS NULL THEN '003'-- No Zone
													ELSE z.name END) 
					as seq_zones
			,CAST(o.is_pick_active AS int) as pick_active
			,o.quantity
		FROM dbo.order_lines o
			LEFT JOIN dbo.items m ON o.item_id = m.id
			LEFT JOIN dbo.resources d ON o.resource_id = d.id
			LEFT JOIN dbo.containers c ON o.current_container_id = c.id
			LEFT JOIN dbo.locations l ON o.location_id = l.id
			LEFT JOIN dbo.zones z ON l.zone_id = z.id
		WHERE o.order_id = @entityId
	),
	line_summary as (
		SELECT order_id
			,STRING_AGG(CASE WHEN seq_resource = 1 THEN resource_name END,', ') as resource_name
			,STRING_AGG(CASE WHEN seq_container = 1 THEN container_id END,', ') as container_names
			,STRING_AGG(CASE WHEN seq_items = 1 THEN convert(varchar(max),item_name) END,', ') as item_names
			,Min(item_description) as item_description  -- Will provide a description if there is only 1 item
			,STRING_AGG(CASE WHEN seq_zones = 1 THEN zone_name END,', ') WITHIN GROUP (ORDER BY zone_sort) as order_zones
			,CASE WHEN SUM(pick_active) >= 1 THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT) END as pick_active
			,Sum(quantity) as quantity
			,Count(*) as line_count
			,Count(DISTINCT item_id) as item_count
		FROM rowDetails
		GROUP BY order_id
	)
	SELECT order_id
		,resource_name
		,container_names
		,item_names
		,CASE WHEN item_count > 1 THEN '(Multiple)' ELSE item_description END as item_description
		,CASE WHEN order_zones = 'UNKNOWN' THEN 'All Unknown' ELSE order_zones END as order_zones
		,pick_active
		,quantity
		,line_count
	FROM line_summary
)
GO

DROP TABLE IF EXISTS [dbo].[orders_view]
GO

CREATE VIEW [dbo].[orders_view]
AS
SELECT o.id
	, o.order_number
	, od.order_zones
	, o.priority
	, o.status
	, o.is_packed
	, CAST(COALESCE(od.pick_active,0) AS BIT) AS pick_active
	, od.resource_name
	, od.container_names
	, w.name AS wave_name
	, bt.name AS batch_type
	, c.name as assigned_compartment
	, o.created_date
	, o.ship_by_date
	, o.picked_date
	, o.pick_method
	, Coalesce(od.line_count,0) as line_count
	, Coalesce(od.quantity,0) as total_quantity
	, od.item_names
	, od.item_description
	, o.customer_name
	, o.customer_number
	, o.source
	, o.notes
	, o.custom_1
	, o.custom_2
	, o.custom_3
	, o.custom_4
	, o.custom_5
	, o.carrier
	, o.ship_method
	, o.state
	, o.zip
	, o.country_code
FROM dbo.orders AS o
	OUTER APPLY dbo.fn_entity_line_summary(o.id) od 
	LEFT OUTER JOIN dbo.wave AS w ON w.id = o.wave_id 
	LEFT OUTER JOIN dbo.batch_type AS bt ON bt.Id = o.batch_type_id 
	LEFT OUTER JOIN dbo.compartments AS c ON c.id = o.compartment_id 
GO


