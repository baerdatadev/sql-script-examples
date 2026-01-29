/*
Title: Full Item Load with Soft-Delete + Pareto Recalc (ELT)
Purpose: Merge loaded item data into a DW dimension, handling “missing deletes” via soft-delete + reactivate strategy; refresh Pareto metrics.
Context: Source does not flag deleted items; nightly process must reconcile current source state with DW.
Approach (high level): Batch processing with temp tables; mark all inactive then reactivate seen records; merge by stable business keys; recompute Pareto as part of the same batch job.
Key techniques showcased: Batch ELT; MERGE reconciliation patterns; soft-delete handling; temp table usage for performance.
Notes on sanitization: Table/column names generalized; logging/error handling noted as not yet standardized at time of writing.
*/

DROP PROCEDURE IF EXISTS [dw].[sp_load_Items_full]
GO

CREATE PROCEDURE [dw].[sp_load_Items_full]
	@batchSize Int = 5000
AS
BEGIN
DECLARE @end bit = 0x0;
	DECLARE @processId UNIQUEIDENTIFIER;
	DECLARE @message varchar(500);
	DECLARE @rowCount int = 0;
	DECLARE @totalRecords int = 0;
	DECLARE @targetcount int = 0;
	DECLARE @recordCount int = 0;
	DECLARE @spStartDate datetime = GetDate();
	DECLARE @nextDate datetime = GetDate();

	SET @message =  Concat('Starting process at ',FORMAT(@spStartDate,'HH:mm:ss'))
	RAISERROR(@message,1,1) with nowait
	
	--All rows get flagged to be deleted; as they are updated the flag is flipped to 'No' to identify active items
	WHILE @recordCount = @batchSize
	BEGIN
		UPDATE TOP (@batchSize) dw.dim_Items
		SET IsDeleted = 'Yes'
		WHERE IsDeleted = 'No'

		SET @recordCount = @@ROWCOUNT
	END

	SET @message = Concat('Updated all records to Deleted at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
	RAISERROR(@message,1,1) with nowait;
	
	WHILE @end = 0x0
	BEGIN
		SET @processId = NEWID();
		
		SET @message =  Concat('Starting process at ',FORMAT(@spStartDate,'HH:mm:ss'),' for process ',@processId);

		With i as (
			SELECT Top (@batchSize) ProcessBatchId
			FROM inbound.items
			WHERE PROCESSBATCHID IS NULL
			ORDER BY UPDATEDDATETIME
		)
		UPDATE i
		SET PROCESSBATCHID = @processId;
		
		SET @targetCount = @@ROWCOUNT;
		SET @rowCount = @targetCount;
		SET @totalRecords = @totalRecords + @rowCount;
		
		IF @rowCount = 0
		BEGIN
			SELECT @end = 0x1;
			BREAK;
		END
		
		SET @message = Concat('Updated ',Format(@rowCount,'N0'),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
		RAISERROR(@message,1,1) with nowait;

		SELECT TOP 0 *
		INTO #batchItems
		FROM inbound.items;

		INSERT INTO #batchItems (
				Id
			  ,siteCode
			  ,ProcessBatchId
			  ,ItemNumber
			  ,ItemDescription
			  ,ImageUrl
			  ,ItemWeight
			  ,ItemCube
			  ,Length
			  ,Width
			  ,Height
			  ,IsActive
			  ,Unitcost
			  ,Value
			  ,CaseQuantity
			  ,Category
			  ,Subcategory
			  ,Department
			  ,Custom1
			  ,Custom2
			  ,Custom3
			  ,Custom4
			  ,ExternalId
			  ,CreateDateTime
			  ,UpdatedDateTime
			  ,LastPickedDateTime
			  ,PickfaceMaxQuantity
			  ,PickfaceMinQuantity

			  ,ReorderPoint
			  ,HTSCode
			  ,CountryOfOrigin
			  ,IsHazardous
			)
		SELECT Id
			  ,siteCode
			  ,ProcessBatchId
			  ,ItemNumber
			  ,ItemDescription
			  ,ImageUrl
			  ,ItemWeight
			  ,ItemCube
			  ,Length
			  ,Width
			  ,Height
			  ,IsActive
			  ,Unitcost
			  ,Value
			  ,CaseQuantity
			  ,Category
			  ,Subcategory
			  ,Department
			  ,Custom1
			  ,Custom2
			  ,Custom3
			  ,Custom4
			  ,ExternalId
			  ,CreateDateTime
			  ,UpdatedDateTime
			  ,LastPickedDateTime
			  ,PickfaceMaxQuantity
			  ,PickfaceMinQuantity
			  ,ReorderPoint
			  ,HTSCode
			  ,CountryOfOrigin
			  ,IsHazardous
		  FROM inbound.ItemsFull
		  WHERE PROCESSBATCHID = @processId;
		  
		CREATE INDEX tempix_batchItems_itemId ON #batchItems(siteCode,Id)
		CREATE INDEX tempix_batchItems_itemNumber ON #batchItems(ItemNumber,siteCode)
		
		--Loading process allows for duplicates and this removes them before being processed
		;WITH dupes AS (
			SELECT Id, siteCode, row_number() OVER( PARTITION BY Id, siteCode ORDER BY UpdatedDateTime DESC) as rn
			FROM #batchItems
		)
		DELETE dupes WHERE rn > 1;
		
		SET @targetCount = @targetCount - @@rowCount
		
		UPDATE #batchItems
		SET CreateDateTime = CASE WHEN CreateDateTime < '2010-01-01' THEN NULL ELSE CreateDateTime END
			,UpdatedDateTime = CASE WHEN UpdatedDateTime < '2010-01-01' THEN NULL ELSE UpdatedDateTime END
			,LastPickedDateTime = CASE WHEN LastPickedDateTime < '2010-01-01' THEN NULL ELSE LastPickedDateTime END
			,ItemDescription = LEFT(ItemDescription,500)
		;
		
		UPDATE i
		SET CreateDateTime_Local = CreateDateTime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone
			,UpdatedDateTime_Local = UpdatedDateTime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone
			,LastPickedDateTime_Local = LastPickedDateTime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone
		FROM #batchItems i
			INNER JOIN dw.dim_Sites s ON i.siteCode = s.siteCode
		;

		ALTER TABLE #batchItems
		ALTER COLUMN ItemDescription varchar(500);
		
		MERGE dw.dim_Items t
		USING #batchItems s
		ON (t.sourceId = s.Id AND t.siteCode = s.siteCode) OR (t.ItemNumber = s.ItemNumber AND t.siteCode = s.siteCode AND t.sourceId IS NULL)
		WHEN MATCHED THEN
			UPDATE SET t.sourceId = CASE WHEN t.sourceId IS NULL THEN s.Id ELSE t.sourceId END
				,t.ItemNumber = s.ItemNumber
				,t.ItemDescription = CAST(Left(s.ItemDescription,500) as varchar(500))
				,t.ItemNumberDescription = CAST(Concat(s.ItemNumber,' - ',Left(s.ItemDescription,500)) as varchar(600))
				,t.ImageUrl = s.ImageUrl
				,t.ItemWeight = s.ItemWeight
				,t.ItemCube = s.ItemCube
				,t.Length = s.Length
				,t.Width = s.Width
				,t.Height = s.Height
				,t.IsActive = CASE s.IsActive WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END
				,t.Unitcost = s.Unitcost
				,t.Value = s.Value
				,t.CaseQuantity = s.CaseQuantity
				,t.Category = COALESCE(NULLIF(s.Category,''),'Not Set')
				,t.Subcategory = COALESCE(NULLIF(s.Subcategory,''),'Not Set')
				,t.Department = s.Department
				,t.Custom1 = s.Custom1
				,t.Custom2 = s.Custom2
				,t.Custom3 = s.Custom3
				,t.Custom4 = s.Custom4
				,t.ExternalId = s.ExternalId
				,t.CreateDateTime_Local = s.CreateDateTime_Local
				,t.UpdatedDateTime_Local = s.UpdatedDateTime_Local
				,t.LastPickedDateTime_Local = s.LastPickedDateTime_Local
				,t.PickfaceMaxQuantity = s.PickfaceMaxQuantity
				,t.PickfaceMinQuantity = s.PickfaceMinQuantity
				,t.ReorderPoint = s.ReorderPoint
				,t.HTSCode = s.HTSCode
				,t.CountryOfOrigin = s.CountryOfOrigin
				,t.IsHazardous = CASE s.IsHazardous WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END
				,t.IsDeleted = 'No'
				,t.dwDateUpdated_utc = GetDate()
		WHEN NOT MATCHED THEN
			INSERT (sourceId, siteCode, ItemNumber, ItemDescription, ItemNumberDescription, ImageUrl, ItemWeight, ItemCube, Length, Width, Height
				,IsActive
				,UnitCost, Value, CaseQuantity, Category, Subcategory, Department
				,Custom1, Custom2, Custom3, Custom4, ExternalId
				,CreateDateTime_Local, UpdatedDateTime_Local, LastPickedDateTime_Local, PickfaceMaxQuantity, PickfaceMinQuantity
				,ReorderPoint, HTSCode, CountryOfOrigin, IsHazardous, IsDeleted, dwDateCreated_utc,dwDateUpdated_utc)
			VALUES (s.Id, s.siteCode, s.ItemNumber, CAST(Left(s.ItemDescription,500) as varchar(500)), CAST(Concat(s.ItemNumber,' - ',Left(s.ItemDescription,500)) as varchar(600)), s.ImageUrl, s.ItemWeight, s.ItemCube, s.Length, s.Width, s.Height
				,CASE s.IsActive WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END
				,s.UnitCost, s.Value, s.CaseQuantity, COALESCE(NULLIF(s.Category,''),'Not Set'), COALESCE(NULLIF(s.Subcategory,''),'Not Set'), s.Department
				,s.Custom1, s.Custom2, s.Custom3, s.Custom4, s.ExternalId
				,s.CreateDateTime_Local, s.UpdatedDateTime_Local, s.LastPickedDateTime_Local, s.PickfaceMaxQuantity, s.PickfaceMinQuantity
				,s.ReorderPoint, s.HTSCode, s.CountryOfOrigin, CASE s.IsHazardous WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END, 'No', GetDate(), GetDate());
		
		SET @message = Concat('Inserted Dim ',Format(@rowCount,'N0'),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
		SET @nextDate = GetDate();
		RAISERROR(@message,1,1) with nowait;
		
		SELECT @rowCount = Count(*) FROM #batchItems s WHERE EXISTS (Select sourceId FROM dw.dim_Items t WHERE t.sourceId = s.Id AND t.siteCode = s.siteCode)
		
		DROP TABLE #batchItems;

		IF @rowCount = @targetCount
		BEGIN
			DELETE FROM inbound.ItemsFull
			WHERE PROCESSBATCHID = @processId

			SET @message = Concat('Finished Item Dimension Load for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
			SET @nextDate = GetDate();
			RAISERROR(@message,1,1) with nowait
		END
		ELSE
		BEGIN
			UPDATE inbound.ItemsFull
			SET ProcessBatchId = NULL
			WHERE ProcessBatchId = @processId

			SET @message = Concat('Unset Item Dimension Load for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
			SET @nextDate = GetDate();
			RAISERROR(@message,1,1) with nowait
		END
	END

	--Load Pareto Data
	--Pre-loading pareto like this gives a nightly update to the data without the expense of running these queries ad-hoc
	BEGIN
		DECLARE @dateOffset INT = 0
		DECLARE @valueOffset varchar(10) = ''

		TRUNCATE TABLE dw.fact_ParetoData
		DROP TABLE IF EXISTS #rangeList

		CREATE TABLE #rangeList (offset int, title varchar(30))

		INSERT INTO #rangeList
		VALUES (-3, '3 Month')
			,(-6, '6 Month')
			,(-9, '9 Month')
			,(-12, '12 Month')
			,(-18, '18 Month')
			,(-24, '24 Month')

		DECLARE rangeCursor CURSOR FOR SELECT * FROM #rangeList

		OPEN rangeCursor
		FETCH NEXT FROM rangeCursor INTO @dateOffset, @valueOffset


		WHILE @@FETCH_STATUS = 0
		BEGIN
			--Pick Summary
			BEGIN
				;WITH summary as (
					SELECT ItemKey
						,Sum(Quantity) as totalQty
						,Sum(Sum(Quantity)) OVER( Order by sum(Quantity) DESC) as runningSum
						,Cast(Sum(Quantity) as float) / Cast(Sum(Sum(Quantity)) OVER () as Float) as contribution
						,Min(RecordDateTime) as startDate
						,Max(RecordDateTime) as endDate
					FROM dw.fact_OrderLineOperation 
					WHERE DateKey > CAST(CONVERT(VARCHAR(8),DATEADD(MONTH,@dateOffset,GetDate()),112) AS INT)
						AND RecordTypeKey_original = 1
					GROUP BY ItemKey
				)
				INSERT INTO dw.fact_ParetoData (ItemKey, ItemTotal, RunningTotal, ContributionPercent, ContributionRank, ContributionPercent_Running, PercentageCategory, PercentageCategory_sort, DateRange, DateRangeStart, DateRangeEnd, Measure)
				SELECT ItemKey
					,totalQty
					,runningSum
					,contribution
					,ROW_NUMBER() OVER (Order by contribution desc) as contributionRank
					,Sum(contribution) OVER (Order by contribution desc) as contributionPercentage
					,CASE CEILING(Sum(contribution) OVER (Order by contribution desc) * 10) 
						WHEN 1 then 'Top 10%'
						WHEN 2 then '11-20%'
						WHEN 3 then '21-30%'
						WHEN 4 then '31-40%'
						WHEN 5 then '41-50%'
						WHEN 6 then '51-60%'
						WHEN 7 then '61-70%'
						WHEN 8 then '71-80%'
						WHEN 9 then '81-90%'
						WHEN 10 then 'Last 100%'
						ELSE 'Last 100%'
						END as contributionCategory
					,COALESCE(NULLIF(CEILING(Sum(contribution) OVER (Order by contribution desc) * 10),11),10) as category_Sort
					,@valueOffset as dateRange
					,startDate
					,endDate
					,'Picked Qty' as Measure
				FROM summary
				ORDER BY totalQty DESC

				;WITH summary as (
	
					SELECT ItemKey
						,Count(*) as totalQty
						,Sum(Count(*)) OVER( Order by Count(*) DESC) as runningSum
						,CAST(Count(*) as float) /CAST(Sum(Count(*)) OVER () as float) as contribution
						,Min(RecordDateTime) as startDate
						,Max(RecordDateTime) as endDate
					FROM dw.fact_OrderLineOperation 
					WHERE DateKey > CAST(CONVERT(VARCHAR(8),DATEADD(MONTH,@dateOffset,GetDate()),112) AS INT)
						AND RecordTypeKey_original = 1
					GROUP BY ItemKey
				)
				INSERT INTO dw.fact_ParetoData (ItemKey, ItemTotal, RunningTotal, ContributionPercent, ContributionRank, ContributionPercent_Running, PercentageCategory, PercentageCategory_sort, DateRange, DateRangeStart, DateRangeEnd, Measure)
				SELECT ItemKey
					,totalQty
					,runningSum
					,contribution
					,ROW_NUMBER() OVER (Order by contribution desc) as contributionRank
					,Sum(contribution) OVER (Order by contribution desc) as contributionPercentage
					,CASE CEILING(Sum(contribution) OVER (Order by contribution desc) * 10) 
						WHEN 1 then 'Top 10%'
						WHEN 2 then '11-20%'
						WHEN 3 then '21-30%'
						WHEN 4 then '31-40%'
						WHEN 5 then '41-50%'
						WHEN 6 then '51-60%'
						WHEN 7 then '61-70%'
						WHEN 8 then '71-80%'
						WHEN 9 then '81-90%'
						WHEN 10 then 'Last 100%'
						ELSE 'Last 100%'
						END as category
					,COALESCE(NULLIF(CEILING(Sum(contribution) OVER (Order by contribution desc) * 10),11),10) as category_Sort
					,@valueOffset as dateRange
					,startDate
					,endDate
					,'Picked Line Count' as Measure
				FROM summary
				ORDER BY contributionPercentage asc
			END

			FETCH NEXT FROM rangeCursor INTO @dateOffset, @valueOffset
		END
		CLOSE rangeCursor
		DEALLOCATE rangeCursor
		DROP TABLE IF EXISTS #rangeList


		UPDATE i
		SET ParetoLineCategory = pl.PercentageCategory
			,ParetoQtyCategory = pq.PercentageCategory
			,ParetoQtySort = pq.PercentageCategory_sort
			,dwDateUpdated_utc = i.dwDateUpdated_utc
		FROM dw.dim_Items i
			LEFT JOIN dw.fact_ParetoData pl ON i.ItemKey = pl.ItemKey AND pl.Measure = 'Picked Line Count' AND pl.dateRange = '6 Month'
			LEFT JOIN dw.fact_ParetoData pq ON i.ItemKey = pq.ItemKey AND pq.Measure = 'Picked Qty' AND pq.dateRange = '6 Month'
	END
END
GO


