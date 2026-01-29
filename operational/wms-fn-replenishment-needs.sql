/*
Title: Replenishment Candidate Selection (Report Function)
Purpose: Return items/locations needing replenishment from backstock to pickface based on configurable selection strategy.
Context: Front-end reports need a single function supporting multiple levels of configuration and fallback logic.
Approach (high level): Filter orders/batches by date; apply pickface/backstock filters; compute needed replenishment using available inventory rules.
Key techniques showcased: Parameter-driven reporting; defensive logic for partially configured masters; window functions for prioritized selection.
Notes on sanitization: Table/column names generalized.
*/

CREATE FUNCTION [dbo].[replenishment_report_data] (
    @openOrderType int, -- OpenOrders (0), OpenBatches (1)
    @locationSelectType int, -- Minquantity (0), AgeOfInventory (1), LotNumber (2)
    @startDate datetime2, --used to filter Open Orders by their ship-by-date
    @endDate datetime2, --used to filter Open Orders by their ship-by-date
    @pickfaceFilter varchar(500), -- Comma separated list of IDs or null
    @backstockFilter varchar(500) -- Comma separated list of IDs or null
)
RETURNS TABLE
AS
RETURN (
/*
Example use

SELECT *
FROM dbo.replenishment_report_data(0,2,'2020-01-01','2020-01-07',null,'3,5,7')
*/

WITH 
-- Split the inputs to allow future comparisons
backstockZones as (
	SELECT value as zone_id FROM STRING_SPLIT(@backstockFilter,',')
),
pickfaceZones as (
	SELECT value as zone_id FROM STRING_SPLIT(@pickfaceFilter,',')
),

-- Calculate backstock quantities per item, for items in matching backstock zones
backstockQty AS (
    SELECT
        Id,
        Sum(quantity) AS quantity,
        STRING_AGG(Concat(location_name,' [',quantity,']'),';') AS backstock_locations,
        STRING_AGG(location_id,',') AS Backstocklocation_ids,
        Min(CASE WHEN locRow = 1 THEN Concat(location_name,' [',quantity,']') ELSE NULL END) AS recommended_location,
        Min(CASE WHEN locRow = 1 THEN location_id ELSE NULL END) AS recommended_location_id
    FROM  (
        SELECT
            im.Id,
            l.Id AS location_id,
            l.name as location_name,
            i.quantity,
            ROW_NUMBER() OVER (
                PARTITION BY
                    i.item_id, z.replenishable
                ORDER BY
                    CASE WHEN @locationSelectType = 0 THEN i.quantity END ASC,
                    CASE WHEN @locationSelectType = 1 THEN i.created_date END ASC,
                    CASE WHEN @locationSelectType = 2 THEN lot.expiration_date END ASC
            ) AS locRow
        FROM
            dbo.items im
            INNER JOIN dbo.inventories i ON im.Id = i.item_id
            INNER JOIN dbo.locations l ON i.location_id = l.Id
            LEFT JOIN dbo.zones z ON l.zone_id = z.Id
            LEFT JOIN dbo.lots lot ON i.lot_id = lot.Id
        WHERE
			im.IsActive = 1 
			AND z.Type = 'backstock'
			AND (
					NULLIF(@backstockFilter,'') IS NULL 
					OR z.id IN (SELECT zone_id FROM backstockZones)
				)
    ) b 
    WHERE locRow <= 5
    GROUP BY Id
)

-- Calculate pickface quantities per item
-- Items not in pickfaceFilter are NOT filtered; removing them at this step would show them as "out of stock" at a later step
,pickfaceQty AS (
    SELECT
        im.Id,
		Max(CASE WHEN NULLIF(@pickfaceFilter,'') IS NULL OR bz.zone_id IS NOT NULL THEN 1 ELSE 0 END) as inZone,
        Sum(i.quantity) AS quantity
    FROM
        dbo.items im
        INNER JOIN dbo.inventories i ON im.Id = i.item_id
        INNER JOIN dbo.locations l ON i.location_id = l.Id
        LEFT JOIN dbo.zones z ON l.ZoneId = z.Id
		LEFT JOIN pickfaceZones bz ON z.Id = bz.zone_id
	WHERE
		im.IsActive = 1 
		AND z.Type = 'pickface' 
		AND z.replenishable = 1
	GROUP BY im.Id
)

-- Calculate how many items are on orders, waiting to be picked
,openOrderQty AS (
    SELECT
        l.item_id AS Id,
        Sum(l.quantity) quantity
    FROM
        dbo.lines l
        INNER JOIN dbo.orders o ON l.OrderHeaderId = o.Id
    WHERE
        l.Status IN ('open','inprocess') 
		AND	EXISTS (SELECT 1 FROM dbo.inventories i WHERE i.item_id = l.item_id) 
		AND CASE @openOrderType
            WHEN 0 THEN -- OpenOrders
                CASE WHEN o.ship_by_date BETWEEN @startDate AND @endDate THEN 1 ELSE 0 END
            WHEN 1 THEN --OpenBatches
                CASE WHEN o.wave_id IS NOT NULL THEN 1 ELSE 0 END
        END = 1
    GROUP BY l.item_id
)

SELECT
    Id,
    item_number,
    item_description,
    pickface_zone,
    open_order_qty,
    min_qty,
    max_qty,
    CASE
        WHEN max_qty > 1 THEN GREATEST(max_qty - pickface_qty, min_qty - pickface_qty + open_order_qty)
        ELSE min_qty - pickface_qty + open_order_qty
    END AS order_requested_qty,
    CASE
        WHEN min_qty <= 1 THEN LEAST(open_order_qty - pickface_qty, backstock_qty)
        WHEN max_qty <= 1 THEN LEAST(min_qty + open_order_qty, backstock_qty)
        ELSE LEAST(max_qty - pickface_qty, backstock_qty) 
    END AS suggested_replen_qty,
    backstock_locations AS SuggestedLocations,
    backstock_location_ids AS Suggestedlocation_ids,
    recommended_location,
    recommended_location_id
FROM (
    SELECT
        im.id,
        im.item_number,
        im.item_description,
        z.name AS pickface_zone,
        im.pickface_min_qty AS min_qty,
        im.pickface_max_qty AS max_qty,
        COALESCE(o.quantity, 0) AS open_order_qty,
        COALESCE(p.quantity, 0) AS pickface_qty,
        COALESCE(b.quantity, 0) AS backstock_qty,
        b.backstock_locations,
        b.backstock_location_ids,
        b.recommended_location,
        b.recommended_location_id
    FROM
        dbo.items im
        INNER JOIN backstockQty b ON b.Id = im.Id -- Items must have backstock to be considered for replenishment
        LEFT JOIN dbo.zones z ON z.Id = im.pickface_zone_id
        LEFT JOIN pickfaceQty p ON p.Id = im.Id
        LEFT JOIN openorderQty o ON o.Id = im.Id
    WHERE
        im.IsActive = 1
		AND EXISTS (SELECT 1 FROM dbo.Inventories i WHERE i.item_id = im.Id)
		AND (p.inZone = 1 OR p.Id IS NULL) -- filters items WITH inventory outside the pickface zone
		AND CASE WHEN NULLIF(@pickfaceFilter,'') IS NULL
					OR z.Id IS NULL
					OR z.Id IN (SELECT zone_id FROM pickfaceZones) 
				THEN 1 
				ELSE 0 END = 1 -- filters items WITHOUT inventory if they have been configured to other pickface zones
) t
WHERE
    (
		open_order_qty > pickface_qty
		OR (pickface_qty < min_qty AND min_qty > 1)
		OR pickface_qty IS NULL
	)
    AND (
		CASE WHEN min_qty <= 1 THEN LEAST(open_order_qty - pickface_qty, backstock_qty)
			WHEN max_qty <= 1 THEN LEAST(min_qty + open_order_qty, backstock_qty)
			ELSE LEAST(max_qty - pickface_qty, backstock_qty) 
		END
	) > 0
)
GO