/*
Title: Transaction Log ELT with Derived Activity Time
Purpose: Transform staged transactional logs into DW structures and compute “activity time” using prior-user events.
Context: Real-time dashboard tables need frequent updates of production data; periodic consolidation into long-term DW storage occurs later
Approach (high level): Load from staging to warehouse structures; compute activity-time deltas per user/process using prior event timestamps; apply defaults where needed.
		"batch" procedure identifies defined number of unique records to process, multiple instances can be run simultaneously; orchestration procedure loops and calls for a period of time between scheduled runs
Key techniques showcased: ELT pipeline patterns; derived metrics from event streams; procedural control flow; defaults for sparse data.
Notes on sanitization: Table/column names generalized.
*/

DROP PROCEDURE IF EXISTS staging.sp_loadTransactionLogs;
GO

CREATE PROCEDURE staging.sp_loadTransactionLogs
AS
BEGIN
	DECLARE @message varchar(500);
	DECLARE @returnCode int;
	DECLARE @iterationCount int = 0
	DECLARE @secondsrun int = 0
	DECLARE @spStartDate datetime = GetDate();


    -- New Variables for Default Activity Times
    DECLARE @defaultPickPack INT;
    DECLARE @defaultReceiving INT;
    DECLARE @defaultPutaway INT;
    DECLARE @defaultInventory INT;
    DECLARE @defaultReplenish INT;
    DECLARE @defaultCycleCount INT;

    -- Pull Default Activity Times
    SELECT @defaultPickPack = ActivityTimeDefault_PickPack,
				   @defaultReceiving = ActivityTimeDefault_Receiving,
				   @defaultPutaway = ActivityTimeDefault_Putaway,
				   @defaultInventory = ActivityTimeDefault_Inventory,
				   @defaultReplenish = ActivityTimeDefault_Replenish,
				   @defaultCycleCount = ActivityTimeDefault_CycleCount
    FROM dw.dim_Sites;

	
	--RETURN -1
	SET @message =  Concat('Starting process at ',FORMAT(@spStartDate,'HH:mm:ss'))
	RAISERROR(@message,1,1) with nowait

	WHILE @secondsrun < 240
	BEGIN

		EXEC @returnCode = staging.sp_loadTransactionLogs_batch
								 @defaultPickPack = @defaultPickPack,
								 @defaultReceiving = @defaultReceiving,
								 @defaultPutaway = @defaultPutaway,
								 @defaultInventory = @defaultInventory,
								 @defaultReplenish = @defaultReplenish,
								 @defaultCycleCount = @defaultCycleCount;
		IF @returnCode = -1
		BEGIN
			RETURN 1
		END

		SET @secondsrun = datediff(SECOND,@spStartDate,getdate())

		SET @message =  Concat('Iteration ',@iterationCount,' processed for ',@secondsrun)
		RAISERROR(@message,1,1) with nowait
		
		SET @iterationCount = @iterationCount + 1;
	END

	
END
GO

DROP PROCEDURE IF EXISTS [staging].[sp_loadTransactionLogs_batch]

/****** Object:  StoredProcedure [staging].[sp_loadTransactionLogs_batch]    Script Date: 9/10/2023 4:28:35 PM ******/
SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE PROCEDURE [staging].[sp_loadTransactionLogs_batch]
	@batchSize Int = 5000,
	@defaultPickPack INT,
    @defaultReceiving INT,
    @defaultPutaway INT,
    @defaultInventory INT,
    @defaultReplenish INT,
    @defaultCycleCount INT
AS
BEGIN
	DECLARE @processId UNIQUEIDENTIFIER;
	DECLARE @message varchar(500);
	DECLARE @targetCount int = 0;
	DECLARE @rowCount int = 0;
	DECLARE @checkCount int = 0;
	DECLARE @totalRecords int = 0;
	DECLARE @hasDshbdRecords int;
	DECLARE @spStartDate datetime = GetDate();
	DECLARE @nextDate datetime = GetDate();

	DECLARE @minDateKey int
	DECLARE @maxDateKey int
	SET @processId = NEWID();

	SET @message =  Concat('Starting process at ',FORMAT(@spStartDate,'HH:mm:ss'),' for process ',@processId)
	RAISERROR(@message,1,1) with nowait

	;With i as (
		SELECT Top (@batchSize) ProcessBatchId
		FROM inbound.transaction_logs
		WHERE PROCESSBATCHID IS NULL
		ORDER BY RECORDDATETIME
	)
	UPDATE i
	SET PROCESSBATCHID = @processId;
		
	SET @targetCount = @@ROWCOUNT;
	SET @rowCount = @targetCount;
	SET @totalRecords = @totalRecords + @rowCount;

	IF @rowCount = 0
	BEGIN
		RETURN -1;
	END
		
		SET @message = Concat('Updated Inbound ',Format(@rowCount,'N0'),' for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
		RAISERROR(@message,1,1) with nowait;
		

		SELECT TOP 0 *
		INTO #batchTransactionLogs
		FROM staging.transaction_logs
		
		INSERT INTO #batchTransactionLogs(
			Id 
			,siteCode 
			,LoadedByBatchId
			,OrderNumber
			,Batch 
			,ItemNumber
			,Location1
			,Location2
			,DateTime1
			,Qty1 
			,Qty2 
			,[User]
			,Device
			,Lot 
			,PoNumber
			,ContainerName --Reduce 450
			,RecordDateTime 
			,Type
			,Custom1
			,Custom2
			,Custom3
			,Custom4
			,Custom5
			,Notes 
			,Status
			,ReasonCode
			,ContainerType --Reduce 250
			,OrderType
			,SalesChannel
			,OrderSequence
			,OrderPickMethodId
			,OrderCustom1
			,OrderCustom2
			,OrderCustom3
			,OrderCustom4
		)
		SELECT ID
			,SITECODE
			,PROCESSBATCHID
			,ORDERNUMBER
			,BATCH
			,ITEMNUMBER
			,LOCATION1
			,LOCATION2
			,DATETIME1
			,QTY1
			,QTY2
			,[USER]
			,DEVICE
			,LOT
			,PONUMBER
			,CONTAINERNAME
			,RECORDDATETIME
			,TYPE
			,CUSTOM1
			,CUSTOM2
			,CUSTOM3
			,CUSTOM4
			,CUSTOM5
			,NOTES
			,STATUS
			,REASONCODE
			,CONTAINERTYPE
			,ORDERTYPE
			,SALESCHANNEL
			,ORDERSEQUENCE
			,ORDERPICKMETHOD
			,ORDERCUSTOM1
			,ORDERCUSTOM2
			,ORDERCUSTOM3
			,ORDERCUSTOM4
		FROM inbound.transaction_logs 
		WHERE PROCESSBATCHID = @processId;
		
		CREATE INDEX tempix_batchTransactionLogs_orderAttributeHash ON #batchTransactionLogs(OrderAttributeHash)
		CREATE INDEX tempix_batchTransactionLogs_orderNumberHash ON #batchTransactionLogs(OrderNumberHash)
		CREATE INDEX tempix_batchTransactionLogs_type ON #batchTransactionLogs(Type)
		CREATE INDEX tempix_batchTransactionLogs_siteCodeId ON #batchTransactionLogs(siteCode,Id)

		;WITH dupes AS (
			SELECT Id, siteCode, row_number() OVER( PARTITION BY Id, siteCode ORDER BY dwDateCreated) as rn
			FROM #batchTransactionLogs
		)
		DELETE dupes WHERE rn > 1

		SET @targetCount = @targetCount - @@rowCount
		SELECT @rowCount = Count(*) FROM #batchTransactionLogs
		
		SET @message = Concat('Inserted and dedupe Temp for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait

		IF @targetCount = @rowCount
		BEGIN

			-- Update Key Fields
			BEGIN
				UPDATE l
				SET RecordDateTime = NULL
				FROM #batchTransactionLogs l
				WHERE RecordDateTime < '2010-01-01'
				
				
				UPDATE l
				SET DateKey = COALESCE(CAST(CONVERT(VARCHAR(8),CASE WHEN (l.RecordDateTime>='2020-04-08 22:30:00' AND l.type=22) OR l.RecordDateTime >= '2020-05-20 22:30:00' THEN l.RecordDatetime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone ELSE l.RecordDateTime END,112) AS INT),-1)
					,TimeKey = COALESCE(CAST(FORMAT(CASE WHEN (l.RecordDateTime>='2020-04-08 22:30:00' AND l.type=22) OR l.RecordDateTime >= '2020-05-20 22:30:00' THEN l.RecordDatetime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone ELSE l.RecordDateTime END,'HHmm') as int),-1)
					,RecordDateTime_Local = CASE WHEN (l.RecordDateTime>='2020-04-08 22:30:00' AND l.type=22) OR l.RecordDateTime >= '2020-05-20 22:30:00' THEN l.RecordDatetime AT TIME ZONE 'UTC' AT TIME ZONE s.TimeZone ELSE l.RecordDateTime END
					,DeltaQty = CASE r.InventoryCategory WHEN 'Count' THEN l.Qty2 - l.Qty1 
														WHEN 'Delete' THEN l.Qty1 * -1
														WHEN 'Add' THEN l.Qty1
														WHEN 'Move' THEN 0
														ELSE null END
					
                    ,RecordTypeKey =  CASE  [Type]	WHEN 1 THEN CASE WHEN Batch IS NULL THEN 998 
														WHEN Batch LIKE '%SingleLines%' THEN 999 
														WHEN Batch LIKE '%Module%' THEN 997
														WHEN ContainerType LIKE '%BulkProcess%' THEN 996
														ELSE [Type] END
										WHEN 46 THEN 8
										WHEN 47 THEN 8
										ELSE Type
									END                    
					,OrderAttributeHash = HASHBYTES('SHA2_256',REPLACE(UPPER(CONCAT(
							Coalesce(l.OrderType,''),Coalesce(l.SalesChannel,''),
							Coalesce(Cast(l.OrderSequence as varchar),''),Coalesce(COALESCE(ope.Name,Cast(l.OrderPickMethodId as varchar)),''),
							Coalesce(l.OrderCustom1,''),Coalesce(l.OrderCustom2,''),Coalesce(l.OrderCustom3,''),Coalesce(l.OrderCustom4,'')
							)),' ',''))
					,OrderNumberHash = HASHBYTES('SHA2_256',UPPER(Concat(l.siteCode,l.OrderNumber)))
					,ActivityTime_Seconds = CASE [Type] WHEN 40 THEN 0 ELSE l.ActivityTime_Seconds END
					,ReasonCode = CASE WHEN r.DefaultReasonCode NOT IN ('NA','Dynamic') THEN r.DefaultReasonCode ELSE Reasoncode END
					,ContainerType = CASE WHEN l.ContainerType IS NULL AND r.processCategory IN ('Pick','Pack') THEN
											CASE WHEN l.Batch IS NULL THEN 'SinglePick' 
												WHEN l.Batch like '%SingleLines%' THEN 'SingleLines'
												WHEN l.Batch like '%Module%' THEN 'ModulePick'
												WHEN l.Batch IS NOT NULL THEN 'Unknown'
												ELSE ContainerType END
									ELSE ContainerType END
					,OrderPickMethodName = COALESCE(ope.Name,Cast(l.OrderPickMethodId as varchar))
					,DashboardEligible = CASE WHEN DATEDIFF(DAY,l.RecordDateTime,GetDate()) <= 7 THEN 1 ELSE 0 END
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_Sites s ON l.siteCode = s.siteCode
					INNER JOIN dw.dim_RecordType r ON l.Type = r.RecordTypeKey
					LEFT JOIN dbo.masterEnums ope ON l.OrderPickMethodId = ope.Code AND ope.EnumGroup = 'OrderPickMethod';

				SET @message = Concat('Finished Key Fields for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END

			-- Users Dim
			BEGIN
				INSERT INTO dw.dim_Users(UserName, siteCode, Active, dwDateCreated_utc, dwDateUpdated_utc)
				SELECT DISTINCT l.[User], l.siteCode, 'Yes', GetDate(), GetDate()
				FROM #batchTransactionLogs l
				WHERE l.[User] IS NOT NULL AND l.[User] <> ''
					AND NOT EXISTS (SELECT UserKey FROM dw.dim_Users d WHERE l.[User] = d.UserName AND l.siteCode = d.siteCode);

				UPDATE l
				SET UserKey = b.UserKey
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_Users b ON l.[User] = b.UserName AND l.siteCode = b.siteCode
				WHERE l.UserKey IS NULL

				SET @message = Concat('Finished Users Dim for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END

			-- ReasonCode Dim
			BEGIN
				INSERT INTO dw.dim_ReasonCodes (Reasoncode, dwDateCreated_utc, dwDateUpdated_utc)
				SELECT DISTINCT l.ReasonCode, GetDate(), GetDate()
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_RecordType r ON l.Type = r.RecordTypeKey
				WHERE r.DefaultReasonCode <> 'NA' AND l.ReasonCode IS NOT NULL AND l.ReasonCode <> ''
					AND NOT EXISTS (SELECT ReasonCodeKey FROM dw.dim_ReasonCodes d WHERE l.ReasonCode = d.Reasoncode);

				UPDATE l
				SET ReasonCodeKey = b.ReasonCodeKey
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_RecordType r ON l.Type = r.RecordTypeKey
					INNER JOIN dw.dim_ReasonCodes b ON l.ReasonCode = b.Reasoncode
				WHERE r.DefaultReasonCode <> 'NA' AND l.ReasonCodeKey IS NULL

				SET @message = Concat('Finished ReasonCode Dim for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END

			-- PickMethod Dim
			BEGIN
				INSERT INTO dw.dim_PickMethods(PickMethod, PickMethodType, CartType, CartTypeDescription, dwDateCreated_utc, dwDateUpdated_utc)
				SELECT DISTINCT CASE l.RecordTypeKey WHEN 998 THEN 'Single Pick'
													WHEN 999 THEN 'SingleLines Batch'
													WHEN 997 THEN 'Module Batch'
													WHEN 996 THEN 'Bulk Batch'
													ELSE 'Standard Batch' END as PickMethod,
								CASE l.RecordTypeKey WHEN 998 THEN 'Single Pick'
													WHEN 999 THEN 'Batch Pick'
													WHEN 997 THEN 'Module Pick'
													WHEN 996 THEN 'Batch Pick'
													ELSE 'Batch Pick' END as PickMethodType,
								l.ContainerType, l.ContainerType, GetDate(), GetDate()
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_RecordType r ON l.Type = r.RecordTypeKey
				WHERE r.ProcessCategory IN ('Pick','Pack') AND l.ContainerType IS NOT NULL AND l.ContainerType <> ''
					AND NOT EXISTS (SELECT PickMethodKey FROM dw.dim_PickMethods d WHERE l.ContainerType = d.CartType);
			
				UPDATE l
				SET PickMethodKey = b.PickMethodKey
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_PickMethods b ON l.ContainerType = b.CartType
				WHERE l.PickMethodKey IS NULL

				SET @message = Concat('Finished PickMethod Dim for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END

			-- OrderAttributes Dim
			BEGIN

				
				INSERT INTO dw.dim_OrderAttribute(OrderType, SalesChannel, AssignedArea, OrderSequence, OrderPickMethod,
												Custom1, Custom2, Custom3, Custom4, OrderAttributeHash, dwDateCreated_utc, dwDateUpdated_utc)
				SELECT DISTINCT l.OrderType, l.SalesChannel, l.OrderSequence, l.OrderPickMethodName,
								l.OrderCustom1, l.OrderCustom2, l.OrderCustom3, l.OrderCustom4, l.OrderAttributeHash, GetDate(), GetDate()
				FROM #batchTransactionLogs l
				WHERE l.OrderAttributeHash IS NOT NULL
					AND NOT EXISTS (SELECT OrderAttributeKey FROM dw.dim_OrderAttributes d WHERE l.OrderAttributeHash = d.OrderAttributeHash);

				UPDATE l
				SET OrderAttributeKey = d.OrderAttributeKey
				FROM #batchTransactionLogs l
					INNER JOIN dw.dim_OrderAttributes d ON l.OrderAttributeHash = d.OrderAttributeHash
				WHERE l.OrderAttributeKey IS NULL;

				SET @message = Concat('Finished OrderAttributes Dim for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END

			--Add to Staging and calc activity time
			BEGIN
				
				DELETE s
				FROM staging.transaction_logs s
				WHERE EXISTS (SELECT Id FROM #batchTransactionLogs b WHERE s.siteCode = b.siteCode AND s.Id = b.Id)
				
				INSERT INTO staging.transaction_logs
				SELECT * FROM #batchTransactionLogs

				SELECT @rowCount = Count(*) FROM staging.transaction_logs l WHERE EXISTS (SELECT Id FROM #batchTransactionLogs b WHERE l.Id = b.Id AND l.siteCode = b.siteCode)

				SET @message = Concat('Inserted Staging ',Format(@rowCount,'N0'),' for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait;

				SELECT @minDateKey = Min(DateKey), @maxDateKey = Max(DateKey) FROM #batchTransactionLogs l;

				;WITH sequenced as (
					SELECT Id, RecordDateTime, [User], siteCode, DateKey, Type, NULLIF(lag(RecordDateTime,1,0) OVER (PARTITION BY [User],siteCode,DateKey ORDER BY RecordDateTime),'1900-01-01 00:00:00') as previousDate
					FROM (	
						SELECT l.Id, l.RecordDateTime, l.[User], l.siteCode, l.DateKey, l.Type
						FROM staging.transaction_logs l
							INNER JOIN dw.dim_RecordType r ON l.Type = r.RecordTypeKey
						WHERE r.isActivityRecord = 'Yes' AND l.[User] IS NOT NULL
							AND l.DateKey BETWEEN @minDateKey AND @maxDateKey
						) t
				),
				calculated as (
					SELECT Id, RecordDateTime, [User], siteCode, DateKey, Type
							,datediff(SECOND,previousDate,RecordDateTime) as TimeToPick
					FROM sequenced
				)
				UPDATE l
				SET ActivityTime_Seconds = TimeToPick
				FROM staging.transaction_logs l
					INNER JOIN calculated c ON l.Id = c.Id AND l.siteCode = c.siteCode
				WHERE l.LoadedByBatchId = @processId

				UPDATE staging.transaction_logs 
				SET dshbdLoadCompleted = 1
				WHERE LoadedByBatchId = @processId
				

				SET @message = Concat('Finished Calculated Fields for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
				SET @nextDate = GetDate();
				RAISERROR(@message,1,1) with nowait
			END
			
			-- Load Dashboard Tables
			SELECT @hasDshbdRecords = Count(*) FROM #batchTransactionLogs WHERE DashboardEligible = 1
						
			IF @hasDshbdRecords > 1
			BEGIN
				BEGIN
					--Pick and Pack data
					INSERT INTO dshbd.OrderLineOperation (TabdirId, siteCode, DateKey, TimeKey, RecordTypeKey, RecordTypeKey_original,
						PickMethodKey, OrderAttributeKey, UserKey, ClientKey, ItemNumber, LocationName, BatchName, OrderNumber, CartName, Device, 
						OrderCompleted, Quantity,
						ActivityTime_Seconds_Actual, ActivityTime_Seconds_Adjusted, RecordDateTime, OrderNumberHash, dwDateCreated_utc, dwDateUpdated_utc)
					SELECT l.Id, l.siteCode, l.DateKey, l.TimeKey, Coalesce(l.RecordTypeKey,l.Type,-1), Coalesce(l.Type,-1) as RecordTypekey_Original,
						Coalesce(l.PickMethodKey,-1), Coalesce(l.OrderAttributeKey,-1), Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), l.ItemNumber, l.Location1, l.Batch, l.OrderNumber, l.ContainerName, l.Device,
						CASE WHEN l.RecordTypeKey IN (999,36) THEN 1 ELSE 0 END as OrderCompleted, l.Qty1, 
						l.ActivityTime_Seconds, 
					--	CASE WHEN l.ActivityTime_Seconds > 300 OR l.ActivityTime_Seconds IS NULL THEN 300 ELSE l.ActivityTime_Seconds END as ActivityTime_Adjusted,
						CASE WHEN l.ActivityTime_Seconds > @defaultPickPack OR l.ActivityTime_Seconds IS NULL THEN @defaultPickPack  ELSE l.ActivityTime_Seconds END AS ActivityTime_Adjusted,
						COALESCE(l.RecordDateTime_Local,'1900-01-01'), l.OrderNumberHash, GetDate(), GetDate()
					FROM staging.transaction_logs l
					WHERE l.LoadedByBatchId = @processId
						AND l.DashboardEligible = 1
						AND (l.Type IN (1,40,36) OR (l.Type = 14 AND l.ItemNumber IS NOT NULL))

					-- PickComplete as the lines for a VerifyComplete
					SELECT @checkCount = Count(*) FROM staging.transaction_logs WHERE LoadedByBatchId = @processId AND Type = 9

					IF @checkCount > 0
					BEGIN
						;WITH pickedLines as (
							SELECT p.Id, p.ItemNumber, p.Qty1, p.ContainerName, p.OrderNumberHash, ROW_NUMBER() OVER (PARTITION BY p.OrderNumberHash ORDER BY p.RecordDateTime DESC) as rowNum
							FROM staging.transaction_logs p
							WHERE p.Type = 1
								AND EXISTS (SELECT Id FROM staging.transaction_logs s WHERE s.LoadedByBatchId = @processId AND s.OrderNumberHash = p.OrderNumberHash AND s.Type = 9)
						)
						INSERT INTO dshbd.OrderLineOperation (TabdirId, siteCode, TabdirCopy, DateKey, TimeKey, RecordTypeKey, RecordTypeKey_original,
							PickMethodKey, OrderAttributeKey, UserKey, ClientKey, ItemNumber, LocationName, BatchName, OrderNumber, CartName, Device, 
							OrderCompleted, Quantity,
							ActivityTime_Seconds_Actual, ActivityTime_Seconds_Adjusted, RecordDateTime, OrderNumberHash, dwDateCreated_utc, dwDateUpdated_utc)
						SELECT s.Id, l.siteCode, 1, l.DateKey, l.TimeKey, Coalesce(l.RecordTypeKey,l.Type,-1) as RecordTypeKey, Coalesce(l.Type,-1) as RecordTypekey_Original,
							Coalesce(l.PickMethodKey,-1), Coalesce(l.OrderAttributeKey,-1), Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), s.ItemNumber, null as LocationName, l.Batch, l.OrderNumber, s.ContainerName, l.Device,
							CASE WHEN rowNum = 1 THEN 1 ELSE 0 END as OrderCompleted, s.Qty1, 
							CASE WHEN rowNum = 1 THEN ActivityTime_Seconds ELSE 0 END as ActivityTime_Seconds_Actual, 
							--CASE WHEN rowNum = 1 THEN CASE WHEN ActivityTime_Seconds > 300 OR ActivityTime_Seconds IS NULL THEN 300 ELSE ActivityTime_Seconds END ELSE 0 END
							
					CASE WHEN rowNum = 1  THEN CASE WHEN ActivityTime_Seconds > @defaultPickPack OR ActivityTime_Seconds IS NULL THEN @defaultPickPack ELSE ActivityTime_Seconds END ELSE 0 END, 
							COALESCE(l.RecordDateTime_Local,'1900-01-01'), l.OrderNumberHash, GetDate(), GetDate()
						FROM staging.transaction_logs l
							LEFT JOIN pickedLines s ON l.OrderNumberHash = s.OrderNumberHash
						WHERE l.LoadedByBatchId = @processId
							AND l.DashboardEligible = 1
							AND l.Type = 9
					END

					--PickComplete as the lines for ModulePick
					SELECT @checkCount = Count(*) FROM staging.transaction_logs WHERE LoadedByBatchId = @processId AND Type = 1 AND Batch LIKE 'Module%'

					IF @checkCount > 0
					BEGIN
						;WITH pickedLines as (
							SELECT p.Id, p.ItemNumber, p.OrderNumberHash, ROW_NUMBER() OVER (PARTITION BY p.OrderNumberHash ORDER BY p.RecordDateTime DESC) as rowNum
							FROM staging.transaction_logs p
							WHERE p.LoadedByBatchId = @processId
								AND p.DashboardEligible = 1
								AND p.Type = 1 AND p.Batch LIKE 'Module%'
						)
						INSERT INTO dshbd.OrderLineOperation (TabdirId, siteCode, TabdirCopy, DateKey, TimeKey, RecordTypeKey, RecordTypeKey_original,
							PickMethodKey, OrderAttributeKey, UserKey, ClientKey, ItemNumber, LocationName, BatchName, OrderNumber, CartName, Device, 
							OrderCompleted, Quantity,
							ActivityTime_Seconds_Actual, ActivityTime_Seconds_Adjusted, RecordDateTime, OrderNumberHash, dwDateCreated_utc, dwDateUpdated_utc)
						SELECT l.Id, l.siteCode, 2, l.DateKey, l.TimeKey, 44 as RecordTypeKey, 44 as RecordTypekey_Original,
							Coalesce(l.PickMethodKey,-1), Coalesce(l.OrderAttributeKey,-1), Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), l.ItemNumber, null as LocationName, l.Batch, l.OrderNumber, l.ContainerName, l.Device,
							CASE WHEN rowNum = 1 THEN 1 ELSE 0 END as OrderCompleted, l.Qty1, 
							CASE WHEN rowNum = 1 THEN ActivityTime_Seconds ELSE 0 END as ActivityTime_Seconds_Actual, 
							--CASE WHEN rowNum = 1 THEN CASE WHEN ActivityTime_Seconds > 300 OR ActivityTime_Seconds IS NULL THEN 300 ELSE ActivityTime_Seconds END ELSE 0 END
							
							CASE WHEN rowNum = 1  THEN CASE WHEN ActivityTime_Seconds > @defaultPickPack OR ActivityTime_Seconds IS NULL THEN @defaultPickPack ELSE ActivityTime_Seconds END
							ELSE 0 END,
							COALESCE(l.RecordDateTime_Local,'1900-01-01'), l.OrderNumberHash, GetDate(), GetDate()
						FROM staging.transaction_logs l
							INNER JOIN pickedLines s ON l.Id = s.Id
					END
				
					-- Inbound data
					INSERT INTO dshbd.InboundOperation (TabdirId, siteCode, DateKey, TimeKey, RecordtypeKey, RecordTypeKey_original,
						UserKey, ClientKey, ItemNumber, LocationName, PoNumber, Device, Quantity,
						ActivityTime_Seconds_Actual, ActivityTime_Seconds_Adjusted, RecordDateTime, dwDateCreated_utc, dwDateUpdated_utc)
					SELECT l.Id, l.siteCode, l.DateKey, l.TimeKey, Coalesce(l.RecordTypeKey,l.Type,-1) as RecordTypeKey, Coalesce(l.Type,-1) as RecordTypekey_Original,
						Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), l.ItemNumber, l.Location1, l.PoNumber, l.Device, l.Qty1,
						l.ActivityTime_Seconds, 
						-- CASE WHEN l.ActivityTime_Seconds > 900 OR l.ActivityTime_Seconds IS NULL THEN 900 ELSE l.ActivityTime_Seconds END as ActivityTime_Adjusted,
										  
					   CASE WHEN l.Type = 12 THEN CASE WHEN l.ActivityTime_Seconds > @defaultPutaway OR l.ActivityTime_Seconds IS NULL   THEN @defaultPutaway  ELSE l.ActivityTime_Seconds END 

						   WHEN l.Type = 10 THEN CASE 	WHEN l.ActivityTime_Seconds > @defaultReceiving OR l.ActivityTime_Seconds IS NULL  THEN @defaultReceiving  ELSE l.ActivityTime_Seconds END ELSE l.ActivityTime_Seconds END AS ActivityTime_Adjusted ,
				
						COALESCE(l.RecordDateTime_Local,'1900-01-01'), GetDate(), GetDate()
					FROM staging.transaction_logs l
					WHERE l.LoadedByBatchId = @processId
						AND l.DashboardEligible = 1
						AND l.Type IN (10,12);
				
					-- Order Operations
					INSERT INTO dshbd.OrderAdmin(TabdirId, siteCode, DateKey, TimeKey, RecordTypeKey, RecordTypeKey_original,
								OrderAttributeKey, UserKey, ClientKey, BatchName, OrderNumber, RecordDateTime, OrderNumberHash, dwDateCreated_utc, dwDateUpdated_utc)
					SELECT l.Id, l.siteCode, l.DateKey, l.TimeKey, Coalesce(l.RecordTypeKey,l.Type,-1) as RecordTypeKey, Coalesce(l.Type,-1) as RecordTypekey_Original,
						Coalesce(l.OrderAttributeKey,-1), Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), l.Batch, OrderNumber,
						COALESCE(l.RecordDateTime_Local,'1900-01-01'), l.OrderNumberHash, GetDate(), GetDate()
					FROM staging.transaction_logs l
						INNER JOIN dw.dim_RecordType r ON r.RecordTypeKey = l.Type
					WHERE l.LoadedByBatchId = @processId
						AND l.DashboardEligible = 1
						AND r.ProcessCategory = 'Order' AND r.InventoryCategory = 'None';
				
					-- Inventory Transactions
					INSERT INTO dshbd.InventoryAdjustments(TabdirId, siteCode, DateKey, TimeKey, RecordTypeKey, RecordTypeKey_original,
						UserKey, ClientKey, ReasonCodeKey, ItemNumber, OriginLocationName, DestinationLocationName, Device, 
						Quantity_Counted, Quantity_Adjustment, Quantity_Adjustment_absolute, AdjustmentIsNegative, AdjustmentSign, HasAdjustment,
						ActivityTime_Seconds_Actual, ActivityTime_Seconds_Adjusted, RecordDateTime, dwDateCreated_utc, dwDateUpdated_utc)
					SELECT l.Id, l.siteCode, l.DateKey, l.TimeKey, Coalesce(l.RecordTypeKey,l.Type,-1) as RecordTypeKey, Coalesce(l.Type,-1) as RecordTypekey_Original,
						Coalesce(l.UserKey, -1), Coalesce(l.ClientKey, -1), Coalesce(l.ReasonCodeKey, -1), l.ItemNumber, l.Location1 as OrigLocation, l.Location2 as DestLocation, Device,
						CASE WHEN r.ProcessCategory = 'CycleCount' THEN l.Qty2 ELSE l.Qty1 END as Quantity_Counted, l.DeltaQty as Quantity_Adjustment,
						Abs(l.DeltaQty) as Quantity_Adjustment_Abs, CASE WHEN l.DeltaQty < 0 THEN 'Yes' WHEN l.DeltaQty > 0 THEN 'No' END as isNegative, CASE WHEN l.DeltaQty < 0 THEN 'neg' WHEN l.DeltaQty > 0 THEN 'pos' END as AdjustmentSign, CASE WHEN l.DeltaQty <> 0 THEN 'Yes' ELSE 'No' END as hasAdjustment,
						l.ActivityTime_Seconds, 
						-- CASE WHEN l.ActivityTime_Seconds > 300 OR l.ActivityTime_Seconds IS NULL THEN 300 ELSE l.ActivityTime_Seconds END as ActivityTime_Adjusted,
								
						CASE WHEN r.ProcessCategory = 'CycleCount' THEN CASE WHEN l.ActivityTime_Seconds > @defaultCycleCount OR l.ActivityTime_Seconds IS NULL THEN @defaultCycleCount ELSE l.ActivityTime_Seconds END
      							 WHEN r.ProcessCategory = 'Inventory' and l.Type NOT IN (46, 47) THEN CASE WHEN l.ActivityTime_Seconds > @defaultInventory OR l.ActivityTime_Seconds IS NULL THEN @defaultInventory ELSE l.ActivityTime_Seconds END
						WHEN r.ProcessCategory = 'Inventory' and l.Type  IN (46, 47) THEN CASE WHEN l.ActivityTime_Seconds > @defaultReplenish OR l.ActivityTime_Seconds IS NULL THEN @defaultReplenish ELSE l.ActivityTime_Seconds END  END AS ActivityTime_Adjusted,
	       
						COALESCE(l.RecordDateTime_Local,'1900-01-01'), GetDate(), GetDate()
					FROM staging.transaction_logs l
						INNER JOIN dw.dim_RecordType r ON r.RecordTypeKey = l.Type
					WHERE l.LoadedByBatchId = @processId
						AND l.DashboardEligible = 1
						AND r.ProcessCategory IN ('Inventory','CycleCount');
				
					SET @message = Concat('Loaded Records to Dashboard with ',@totalRecords,' records for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
					SET @nextDate = GetDate();
					RAISERROR(@message,1,1) with nowait
				END		
		
				BEGIN
					WITH linesPicked as (
						SELECT p.TabdirId, p.siteCode, p.RecordDateTime, p.OrderCompleted
							,ROW_NUMBER() OVER (PARTITION BY p.OrderNumberHash ORDER BY p.RecordDateTime DESC) as rowNum
						FROM dshbd.OrderLineOperation p
						WHERE p.RecordTypeKey IN (1,998,997,996)
							AND EXISTS (SELECT Id FROM staging.transaction_logs l WHERE p.OrderNumberHash = l.OrderNumberHash AND l.Type = 0 AND l.LoadedByBatchId = @processId)
					)
					UPDATE linesPicked
					SET OrderCompleted = 1
					WHERE rowNum = 1;
			
					WITH linesPacked as (
						SELECT p.TabdirId, p.siteCode, p.RecordDateTime, p.OrderCompleted, p.ActivityTime_Seconds_Actual, p.ActivityTime_Seconds_Adjusted, l.ActivityTime_Seconds
							,ROW_NUMBER() OVER (PARTITION BY p.OrderNumberHash ORDER BY p.RecordDateTime DESC) as rowNum
						FROM dshbd.OrderLineOperation p
							INNER JOIN staging.transaction_logs l ON p.OrderNumberHash = l.OrderNumberHash AND l.type in (5,14) AND l.ActivityTime_Seconds <> 0 AND l.LoadedByBatchId = @processId
						WHERE p.RecordTypeKey IN (40)
					)
					UPDATE linesPacked
					SET OrderCompleted = 1
						,ActivityTime_Seconds_Actual = ActivityTime_Seconds
						--,ActivityTime_Seconds_Adjusted = CASE WHEN ActivityTime_Seconds > 300 OR ActivityTime_Seconds IS NULL THEN 300 ELSE ActivityTime_Seconds END
						,ActivityTime_Seconds_Adjusted = CASE WHEN ActivityTime_Seconds > @defaultPickPack OR ActivityTime_Seconds IS NULL THEN @defaultPickPack  ELSE ActivityTime_Seconds END

					WHERE rowNum = 1;

				END
			END		

		END
		
		DROP TABLE #batchTransactionLogs;

		IF @rowCount = @targetCount
		BEGIN
			DELETE FROM inbound.transaction_logs
			WHERE PROCESSBATCHID = @processId

			SET @message = Concat('Finished Dashboard Load for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
			SET @nextDate = GetDate();
			RAISERROR(@message,1,1) with nowait
		END
		ELSE
		BEGIN
			UPDATE inbound.transaction_logs
			SET ProcessBatchId = NULL
			WHERE ProcessBatchId = @processId

			SET @message = Concat('Unset Dashboard Load for ',CAST(@processId as varchar(100)),' at ',FORMAT(getDate(),'HH:mm:ss'),' for ',CAST(datediff(SECOND,@nextDate,getDate()) as varchar(10)),' total time is ',CAST(datediff(MINUTE,@spStartDate,getDate()) as varchar(10)));
			SET @nextDate = GetDate();
			RAISERROR(@message,1,1) with nowait
		END

	RETURN 1
END
GO


