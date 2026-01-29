/*
Title: Inventory Live Load (Swap Table Pattern)
Purpose: Replace a reporting table atomically by building a new table, loading it, then swapping it into place.
Context: Reporting consumers require a consistent table; full refresh needed without partial reads during load.
Approach (high level): Drop/create *_load table, populate fully, drop target, rename load into target.
Key techniques showcased: Live-load / swap-table deployment pattern; DDL embedded for pipeline simplicity.
Notes on sanitization: Table/column names generalized; logging/error handling not yet standardized at time of writing.
*/

DROP PROCEDURE IF EXISTS staging.sp_loadInventories;
GO
CREATE PROCEDURE staging.sp_loadInventories
AS
BEGIN
	BEGIN
		DROP TABLE IF EXISTS wos.Inventories_load
		CREATE TABLE wos.[Inventories_load](
			[Id] int NOT NULL PRIMARY KEY,
			[Quantity] int NULL,
			[ItemMasterId] int NULL,
			[OldQuantity] int NULL DEFAULT 0,
			[LocationId] int NULL,
			[CreateDateTime] [datetime] NULL,
			[UserId] [int] NULL,
			[UpdatedDateTime] [datetime] NULL,
			[ItemNumber] nvarchar(80) NULL,
			[ItemDescription] nvarchar(max) NULL,
			[LocationName] VARCHAR(80) NULL,
			[LocationPickSequence] int NULL,
			[LocationType] int NULL,
			[LocationSize] int NULL,
			[LocationAreaName] varchar(255) NULL,
			[LocationZoneName] varchar(max) NULL,
			wosDateAdded datetime default getdate()
		);

		CREATE INDEX ix_inventoryLoad_ItemNumber ON wos.Inventories_load(ItemNumber);
		CREATE INDEX ix_inventoryLoad_Location ON wos.Inventories_load(LocationName);
		CREATE INDEX ix_inventoryLoad_Area ON wos.Inventories_load(LocationAreaName);
	END

	BEGIN
		INSERT INTO wos.Inventories_load (Id, Quantity, ItemMasterId, OldQuantity, LocationId, CreateDateTime, UserId, UpdatedDateTime, 
											ItemNumber, ItemDescription, LocationName, LocationPickSequence, LocationType, LocationSize, LocationAreaName, LocationZoneName)
		SELECT s1.Id, s1.Quantity, s1.ItemMasterId, s1.OldQuantity, s1.LocationId, s1.CreateDateTime, s1.UserId, s1.UpdatedDateTime, 
			s1.ItemNumber, s1.ItemDescription, s1.LocationName, s1.LocationPickSequence, s1.LocationType, s1.LocationSize, s1.LocationAreaName, s1.LocationZoneName
		FROM staging.Inventories s1
			LEFT JOIN staging.Inventories s2 ON s1.Id = s2.Id AND s1.dwDateAdded < s2.dwDateAdded WHERE s2.Id IS NULL;

		TRUNCATE TABLE staging.Inventories
	END

	BEGIN
		DROP TABLE IF EXISTS wos.Inventories;
		EXEC sp_rename 'wos.Inventories_load','Inventories'
		EXEC sp_rename 'wos.Inventories.ix_inventoryLoad_ItemNumber', 'ix_inventory_ItemNumber'
		EXEC sp_rename 'wos.Inventories.ix_inventoryLoad_Location', 'ix_inventory_Location'
		EXEC sp_rename 'wos.Inventories.ix_inventoryLoad_Area', 'ix_inventory_Area'
	END
END
GO