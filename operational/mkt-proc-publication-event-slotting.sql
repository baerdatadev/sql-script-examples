/*
Title: Event Slotting + Publication Export (Template-Driven)
Purpose: Group events by business rules (time-first, then date) and flatten into a fixed-column export for publication templates.
Context: Publishing constraints require Event1..EventN columns; adjacent duplicates at same venue/day must be avoided.
Approach (high level): Identify eligible groupings; prioritize unpublished events; fill holes with previously published events; export to fixed slots.
Key techniques showcased: Ranking/grouping logic; slotting algorithms; “fixed schema export” patterns.
Notes on sanitization: Table/column names generalized.
*/

/*
Business Rules
1. A slot represents an event that has an address, date, and time
2. Multiple events at the same location, at the same time, should be grouped by date: 1/20, 1/22, 1/23 at 6:00 pm
3. Multiple events at the same location, at the same day, should be grouped by time: 1/20 at 4:00 pm, 5:00 pm, 6:00 pm
4. Events should only be grouped by day if they can't be grouped by time
5. Dates or Times must be presented in incrementing order: NOT 1/22, 1/20, 1/23 at 6:00 pm
6. Only 3 events can be grouped together; more than 3 events must flow into another slot
7. Events that have NOT already been in a publication should take priority over those that have
8. After prioritizing new events, ALL slots should be filled with events, even if previously published

The process follows these steps:
1. Identify Slots of grouped events, first grouped by Time, then by Date
2. Update all "unused" events so they will appear in the next open slots
3. Review "holes" in the groupings where "used" events could fill in
	A "hole" implies a slot has only 1 or 2 unused events, and a used events could occupy the same slot with an additional date or time
4. Update all "used" events to fill in any empty slots where available
5. Run the query that flattens the details into an export for use in merging into publications

NOTE:  Output is fixed at a specific width to match desired output files.  Comments in final query must be adjusted to allow more or less slots to match output.
If needed, this script can be updated to produce a more dynamic set of slots without changing placement of comments.

Explanation of Ranking Functions:
SlotID:  This is an ID that identifies the "slot".  Up to 3 events can have the same SlotID
After an initial SlotKey is generated, an incrementing number is added to group up to 3 events together.
rm.SlotKey + Right('00'+Cast((rm.LocationRank-1)/3 as varchar(5)),2)
Reducing the rank by 1 and dividing by an integer (3-1 = 2 / 3 = 0), results in the floor and an incrementing id, grouped by 3
Adding '00' and taking the right turns this into a 2-digit string '00' or '19'

LocationRank: An incrementing value showing the order that events should be sorted to have the date or time presented correctly
Within a grouping, the initial rank could increase indefinitely; that should be reset every 3rd event to show 1st, 2nd, 3rd position
rm.locationRank - ((rm.locationRank-1)/3*3
Subtracts a factor of 3 based on the same groupings used for the SlotID
If location Rank is 23:  (23-1)/3 = 7 * 3 = 21  23-21 = 2 indicating this event is in the 2nd position of the 8th slot
*/

DECLARE @eventDateCutoff date = '2014-10-29'

-- Setup only those events we need, based off the insertion date to the publication.
TRUNCATE TABLE dbo.publication_events;

INSERT INTO dbo.publication_events (
		EventDate
		,EventTime
		,VenueName
		,VenueAddress
		,VenueCity
		,VenueState
		,VenueCounty
		,VenueZip
		,VenueStateCounty
		,AddressHash
		,UsedFlag
		,PublicationTitle
		,InsertionDate
	)
SELECT DISTINCT me.EventDate
	,me.EventTime
	,me.VenueName
	,me.VenueAddress
	,me.VenueCity
	,me.VenueState
	,me.VenueCounty
	,me.VenueZip
	,me.VenueStateCounty
	,me.AddressHash
	,me.UsedFlag
	,new.PublicationTitle
	,ins.InsertionDate
FROM dbo.source_events me
	INNER JOIN	dbo.event_counties new ON me.VenueStateCounty = new.StateCounty
	INNER JOIN	dbo.publication_dates ins ON ins.PubName = new.PublicationTitle AND ins.InsertionDate <= me.EventDate;
	--Not filtered by @eventDateCutoff because the events can be grouped with earlier events that meet the cutoff.
	
--Updates events that can be grouped by TIME
UPDATE dbo.publication_events
	SET GroupType = rm.GroupType,
		SlotPriority = 0,
		SlotID = rm.SlotKey + Right('00'+Cast((rm.LocationRank-1)/3 as varchar(5)),2)
		LocationRank = rm.locationRank - ((rm.locationRank-1)/3*3
FROM dbo.publication_events nm
	INNER JOIN
	(
		SELECT fm.EventID
			,fm.LocationRank
			,'Time' as GroupType
			,('Time' + cast(cm.RowNum as varchar(6))) as SlotKey
		FROM
			(
				SELECT EventID
					,EventTime
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,Row_Number() OVER (Partition By AddressHash, EventTime, PublicationTitle, InsertionDate Order By EventDate) as LocationRank -- Identifies events that appear on the same Date (multiple Times)
				FROM dbo.publication_events
				WHERE GroupType IS NULL AND UsedFlag = 0

			) as fm
			LEFT JOIN
			(
				SELECT EventTime
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,ROW_NUMBER() OVER (Order By AddressHash, EventTime, PublicationTitle, InsertionDate) as RowNum --Creates a "shared" row number across all events at the same location; used for the SlotID
					,Count(AddressHash) as SlotCount
				FROM dbo.publication_events
				WHERE GroupType IS NULL AND UsedFlag = 0
				GROUP BY AddressHash, EventTime, PublicationTitle, InsertionDate
			) as cm
			ON fm.AddressHash = cm.AddressHash AND fm.EventTime = cm.EventTime AND fm.PublicationTitle = cm.PublicationTitle AND fm.InsertionDate = cm.InsertionDate
		WHERE NOT (fm.LocationRank = cm.SlotCount AND fm.LocationRank%3 = 1) -- Filters out single events
	) as rm
	ON nm.EventID = rm.EventID
	
--Updates events that can be grouped by DATE
UPDATE dbo.publication_events
	SET GroupType = rm.GroupType,
		SlotPriority = 0,
		SlotID = rm.SlotKey + Right('00'+Cast((rm.LocationRank-1)/3 as varchar(5)),2)
		LocationRank = rm.locationRank - ((rm.locationRank-1)/3*3
FROM dbo.publication_events nm
	INNER JOIN
	(
		SELECT fm.EventID
			,fm.LocationRank
			,fm.PublicationTitle
			,'Date' as GroupType
			,('Date' + cast(cm.RowNum as varchar(6))) as SlotKey
		FROM
			(
				SELECT EventID
					,EventDate
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,Row_Number() OVER (Partition By AddressHash, EventDate, PublicationTitle, InsertionDate Order By EventTime) as LocationRank  -- Identifies events that appear on the same Time (multiple Dates)
				FROM dbo.publication_events
				WHERE GroupType IS NULL AND UsedFlag = 0
			) as fm
			LEFT JOIN
			(
				SELECT EventDate
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,ROW_NUMBER() OVER (Order By AddressHash, EventDate, PublicationTitle, InsertionDate) as RowNum  --Creates a "shared" row number across all events at the same location; used for the SlotID
					,Count(AddressHash) as SlotCount
				FROM dbo.publication_events
				WHERE GroupType IS NULL AND UsedFlag = 0
				GROUP BY AddressHash, EventDate, PublicationTitle, InsertionDate
			) as cm
			ON fm.AddressHash = cm.AddressHash AND fm.EventDate = cm.EventDate AND fm.PublicationTitle = cm.PublicationTitle and fm.InsertionDate = cm.InsertionDate
		WHERE NOT (fm.LocationRank = cm.SlotCount AND fm.LocationRank%3 = 1) -- Filters out single events
	) as rm
	ON nm.EventID = rm.EventID

--Updates the rest of the Unused Events with a slotID and rank
Update dbo.publication_events
	SET GroupType = 'None',
		SlotPriority = 0,
		LocationRank = 1,
		SlotID = 'None' + Cast(RowNum as varchar(6))
	FROM dbo.publication_events as mm
		INNER JOIN
		(
			SELECT EventID,
				Row_Number() OVER (ORDER BY EventDate) as RowNum
			FROM dbo.publication_events
			WHERE GroupType IS Null AND UsedFlag = 0
		) as sk
		ON mm.EventID = sk.EventID;

-- Add Previously Used Events into holes in existing slots (up to 3 per slot) grouped on TIME
UPDATE dbo.publication_events
	SET SlotId = used.SlotID
		,GroupType = 'Time'
FROM dbo.publication_events pm
	INNER JOIN
	(
		SELECT slotted.*
			,used.EventID
			,used.LocationRank
			,used.EventDate
		FROM
			(
				SELECT AddressHash, EventTime, PublicationTitle, InsertionDate, SlotID, GroupType, Max(LocationRank) as maxMeet
				FROM dbo.publication_events
				WHERE GroupType IS NOT NULL AND GroupType <> 'Date'
				GROUP BY AddressHash, EventTime, PublicationTitle, InsertionDate, SlotID, GroupType
				HAVING Max(LocationRank)<3
			) as Slotted
			INNER JOIN
			(	
				SELECT AddressHash, EventTime, PublicationTitle, InsertionDate
					,ROW_NUMBER() OVER (Partition By AddressHash, EventTime, PublicationTitle, InsertionDate Order By EventDate) as LocationRank
					,EventID
					,EventDate
				FROM dbo.publication_events
				WHERE GroupType IS NULL --All "unused" events have had the groupType filled in at this point
			) as Used
			ON slotted.AddressHash = used.AddressHash
				AND slotted.PublicationTitle = used.PublicationTitle 
				AND slotted.EventTime = used.EventTime
				AND slotted.InsertionDate = used.InsertionDate
				AND used.LocationRank <= 3-Slotted.maxMeet
		) as Used
	ON pm.EventID = used.EventID

-- Reset the group type for all events in these slots 
-- The slot priority indicates this is a slot with "unused" events
UPDATE dbo.publication_events
	SET GroupType = grouptype.GroupType
		,SlotPriority = 0
FROM dbo.publication_events pm
	INNER JOIN
	(
		SELECT SlotId, GroupType
		FROM dbo.publication_events
		WHERE LocationRank IS NULL AND SlotID IS NOT NULL
		GROUP BY SlotId, GroupType
	) as grouptype
	ON pm.SlotID = grouptype.SlotID


-- Add Previously Used Events into holes in existing slots (up to 3 per slot) grouped on DATE
UPDATE dbo.publication_events
	SET SlotId = used.SlotID
		,GroupType = 'Date'
FROM dbo.publication_events pm
	INNER JOIN
	(
		SELECT slotted.*
			,used.EventID
			,used.LocationRank
			,used.EventTime
		FROM
			(
				SELECT AddressHash, EventDate, PublicationTitle, InsertionDate, SlotID,GroupType, Max(LocationRank) as maxMeet
				FROM dbo.publication_events
				WHERE GroupType IS NOT NULL AND GroupType <> 'Time'
				GROUP BY AddressHash, EventDate, PublicationTitle, InsertionDate, SlotID, GroupType
				HAVING Max(LocationRank)<3
			) as Slotted
				INNER JOIN
			(	
				SELECT AddressHash, EventDate, PublicationTitle, InsertionDate
					,ROW_NUMBER() OVER (Partition By AddressHash, EventDate, PublicationTitle, InsertionDate Order By EventTime) as LocationRank
					,EventID
					,EventTime
				FROM dbo.publication_events
				WHERE GroupType IS NULL --All "unused" events have had the groupType filled in at this point
			) as Used
			ON slotted.AddressHash = used.AddressHash
				AND slotted.PublicationTitle = used.PublicationTitle 
				AND slotted.EventDate = used.EventDate
				AND slotted.InsertionDate = used.InsertionDate
				AND used.LocationRank <= 3-Slotted.maxMeet
		) as Used
	ON pm.EventID = used.EventID

-- Reset the group type for all events in these slots 
-- The slot priority indicates this is a slot with "unused" events
UPDATE dbo.publication_events
	SET GroupType = grouptype.GroupType
		,SlotPriority = 0
FROM dbo.publication_events pm
	INNER JOIN
	(
		SELECT SlotId, GroupType
		FROM dbo.publication_events
		WHERE LocationRank IS NULL AND SlotID IS NOT NULL
		GROUP BY SlotId, GroupType
	) as grouptype
	ON pm.SlotID = grouptype.SlotID

--Rerank the slot with the new events added to it
--LocationRank is reset here; it is included in previous queries to identify the max number of events per slot
UPDATE dbo.publication_events
	SET LocationRank = newOrder.rowNum
FROM dbo.publication_events pm
	INNER JOIN
	(
		SELECT *
			,ROW_NUMBER() OVER (Partition By SlotId ORDER BY EventDate, EventTime) as rowNum
		FROM dbo.publication_events
	) as newOrder
	ON pm.EventID = newOrder.EventID

--Updates Previously Used events that couldn't fit in an existing slot, grouped by TIME
--Slot Priority indicates ALL events are Previously Used
UPDATE dbo.publication_events
	SET GroupType = rm.GroupType,
		SlotPriority = 1,
		SlotID = rm.SlotKey + Right('00'+Cast((rm.LocationRank-1)/3 as varchar(5)),2)
		LocationRank = rm.locationRank - ((rm.locationRank-1)/3*3
FROM dbo.publication_events nm
	INNER JOIN
	(
		SELECT fm.EventID
			,fm.LocationRank
			,'Time' as GroupType
			,('Time' + cast(cm.RowNum as varchar(6))) as SlotKey
		FROM
			(
				SELECT EventID
					,EventTime
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,Row_Number() OVER (Partition By AddressHash, EventTime, PublicationTitle, InsertionDate Order By EventDate) as LocationRank
				FROM dbo.publication_events
				WHERE GroupType IS NULL

			) as fm
			LEFT JOIN
			(
				SELECT EventTime
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,ROW_NUMBER() OVER (Order By AddressHash, EventTime, PublicationTitle, InsertionDate) as RowNum
					,Count(AddressHash) as SlotCount
				FROM dbo.publication_events
				WHERE GroupType IS NULL
				GROUP BY AddressHash, EventTime, PublicationTitle, InsertionDate
			) as cm
			ON fm.AddressHash = cm.AddressHash AND fm.EventTime = cm.EventTime AND fm.PublicationTitle = cm.PublicationTitle AND fm.InsertionDate = cm.InsertionDate
		WHERE NOT (fm.LocationRank = cm.SlotCount AND fm.LocationRank%3 = 1)
	) as rm
	ON nm.EventID = rm.EventID

--Updates Previously Used events that couldn't fit in an existing slot, grouped by DATE
--Slot Priority indicates ALL events are Previously Used
UPDATE dbo.publication_events
	SET GroupType = rm.GroupType,
		SlotPriority = 1,
		SlotID = rm.SlotKey + Right('00'+Cast((rm.LocationRank-1)/3 as varchar(5)),2)
		LocationRank = rm.locationRank - ((rm.locationRank-1)/3*3
FROM dbo.publication_events nm
	INNER JOIN
	(
		SELECT fm.EventID
			,fm.LocationRank
			,fm.PublicationTitle
			,'Date' as GroupType
			,('Date' + cast(cm.RowNum as varchar(6))) as SlotKey
		FROM
			(
				SELECT EventID
					,EventDate
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,Row_Number() OVER (Partition By AddressHash, EventDate, PublicationTitle, InsertionDate Order By EventTime) as LocationRank
				FROM dbo.publication_events
				WHERE GroupType IS NULL
			) as fm
			LEFT JOIN
			(
				SELECT EventDate
					,AddressHash
					,PublicationTitle
					,InsertionDate
					,ROW_NUMBER() OVER (Order By AddressHash, EventDate, PublicationTitle, InsertionDate) as RowNum
					,Count(AddressHash) as SlotCount
				FROM dbo.publication_events
				WHERE GroupType IS NULL
				GROUP BY AddressHash, EventDate, PublicationTitle, InsertionDate
			) as cm
			ON fm.AddressHash = cm.AddressHash AND fm.EventDate = cm.EventDate AND fm.PublicationTitle = cm.PublicationTitle and fm.InsertionDate = cm.InsertionDate
		WHERE NOT (fm.LocationRank = cm.SlotCount AND fm.LocationRank%3 = 1)
	) as rm
	ON nm.EventID = rm.EventID

--Updates the rest of the events with a slotID and rank
--Slot Priority indicates ALL events are Previously Used
Update dbo.publication_events
	SET GroupType = 'None',
		LocationRank = 1,
		SlotPriority = 1,
		SlotID = 'None' + Cast(RowNum as varchar(6))
	FROM dbo.publication_events as mm
		INNER JOIN
		(
			SELECT EventID,
				Row_Number() OVER (ORDER BY EventDate) as RowNum
			FROM dbo.publication_events
			WHERE GroupType IS Null
		) as sk
		ON mm.EventID = sk.EventID;


-- Query to pull out the slotted events.
SELECT
	hm.PublicationTitle as Publication
	,cat.Region
	,Concat(pub.StateAbbr,' ',pub.CountyName) as [County State]
	,hm.InsertionDate as [Insertion Date]
	,cat.Brand
	,cat.CreativeName
	,MAX(CASE WHEN hm.rowNum = 1 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event1
	,MAX(CASE WHEN hm.rowNum = 2 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event2
	,MAX(CASE WHEN hm.rowNum = 3 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event3
	,MAX(CASE WHEN hm.rowNum = 4 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event4
	,MAX(CASE WHEN hm.rowNum = 5 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event5
	,MAX(CASE WHEN hm.rowNum = 6 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event6
	/*,MAX(CASE WHEN hm.rowNum = 7 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event7
	,MAX(CASE WHEN hm.rowNum = 8 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event8			
	,MAX(CASE WHEN hm.rowNum = 9 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event9
	,MAX(CASE WHEN hm.rowNum = 10 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event10
	,MAX(CASE WHEN hm.rowNum = 11 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event11
	,MAX(CASE WHEN hm.rowNum = 12 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event12
	,MAX(CASE WHEN hm.rowNum = 13 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event13
	,MAX(CASE WHEN hm.rowNum = 14 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event14
	,MAX(CASE WHEN hm.rowNum = 15 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event15
	,MAX(CASE WHEN hm.rowNum = 16 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event16
	,MAX(CASE WHEN hm.rowNum = 17 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event17
	,MAX(CASE WHEN hm.rowNum = 18 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event18
	,MAX(CASE WHEN hm.rowNum = 19 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event19
	,MAX(CASE WHEN hm.rowNum = 20 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event20
	,MAX(CASE WHEN hm.rowNum = 21 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event21
	,MAX(CASE WHEN hm.rowNum = 22 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event22
	,MAX(CASE WHEN hm.rowNum = 23 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event23
	,MAX(CASE WHEN hm.rowNum = 24 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event24
	,MAX(CASE WHEN hm.rowNum = 25 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event25
	,MAX(CASE WHEN hm.rowNum = 26 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event26
	,MAX(CASE WHEN hm.rowNum = 27 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event27
	,MAX(CASE WHEN hm.rowNum = 28 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event28
	,MAX(CASE WHEN hm.rowNum = 29 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event29
	,MAX(CASE WHEN hm.rowNum = 30 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event30
	,MAX(CASE WHEN hm.rowNum = 31 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event31
	,MAX(CASE WHEN hm.rowNum = 32 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event32
	,MAX(CASE WHEN hm.rowNum = 33 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event33
	,MAX(CASE WHEN hm.rowNum = 34 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event34
	,MAX(CASE WHEN hm.rowNum = 35 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event35
	,MAX(CASE WHEN hm.rowNum = 36 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event36
	,MAX(CASE WHEN hm.rowNum = 37 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event37
	,MAX(CASE WHEN hm.rowNum = 38 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event38
	,MAX(CASE WHEN hm.rowNum = 39 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event39
	,MAX(CASE WHEN hm.rowNum = 40 THEN
			CONCAT('"',
				VenueCity,CHAR(13)+CHAR(10),
				VenueName,CHAR(13)+CHAR(10),
				VenueAddress,CHAR(13)+CHAR(10),
				SlotDateTimes,'"')
			END) as Event40*/
	,cat.Bullet1
	,cat.Bullet2
	,cat.Bullet3
	,cat.Bullet4
	,cat.Bullet5
	,pub.TFN
	,cat.URL
	,cat.Disclaimer
FROM
	(		
	SELECT
		PublicationTitle
		,InsertionDate
		,SlotDateTimes
		,VenueName
		,VenueAddress
		,VenueCity
		,VenueState
		,VenueZip
		,VenueCounty
		,ROW_NUMBER() OVER (Partition By PublicationTitle, InsertionDate ORDER BY SlotPriority, SortDate, SortTime, VenueCounty, VenueName) as rowNum
	FROM
		(
			SELECT
				Max(mr.LocationRank) as CountEvents
				,Max(Case WHEN mr.LocationRank = 1 THEN mr.EventDate END) as SortDate
				,Max(Case WHEN mr.LocationRank = 1 THEN mr.EventTime END) as SortTime
				,Max(CASE WHEN mr.LocationRank = 1 THEN mr.SlotPriority END) as SlotPriority
				,Replace(Replace(Case
					WHEN Max(Case WHEN mr.LocationRank = 1 THEN mr.GroupType END) = 'Date' THEN 
							--Generates the formatted date/time:  1/20 10:00 a.m., 4:00 p.m. & 5:00 p.m.
							Max(Case WHEN mr.LocationRank = 1 THEN Format(mr.EventDate,'M/dd') END) + 
							Max(Case WHEN mr.LocationRank = 1 THEN ' ' + Format(Cast(mr.EventTime as datetime),'h:mm tt') END) + 
							IsNull(Max(Case WHEN mr.LocationRank = 2 THEN ', ' + Format(Cast(mr.EventTime as datetime),'h:mm tt') END),'') + 
							IsNull(Max(Case WHEN mr.LocationRank = 3 THEN ' & ' + Format(Cast(mr.EventTime as datetime),'h:mm tt') END),'')
					ELSE
							--Generates the formatted date/time:  1/20, 1/22 & 1/25 10:00 a.m.
							Max(Case WHEN mr.LocationRank = 1 THEN Format(mr.EventDate,'M/dd') END) + 
							IsNull(Max(Case WHEN mr.LocationRank = 2 THEN ', ' + Format(mr.EventDate,'M/dd') END),'') + 
							IsNull(Max(Case WHEN mr.LocationRank = 3 THEN ' & ' + Format(mr.EventDate,'M/dd') END),'') + 
							Max(Case WHEN mr.LocationRank = 1 THEN ' ' + Format(Cast(mr.EventTime as datetime),'h:mm tt') END)
					END,'AM','a.m.'),'PM','p.m.') as SlotDateTimes
				
				,mr.SlotID
				,mr.venueName
				,mr.venueAddress
				,mr.venueCity
				,mr.venueState
				,mr.venueZip
				,mr.venueCounty
				,mr.PublicationTitle
				,mr.InsertionDate
			FROM
				dbo.publication_events mr
			WHERE SlotPriority = 0 OR (SlotPriority = 1 AND LocationRank = 1 AND EventDate <= @eventDateCutoff)
			GROUP BY mr.SlotID
				,mr.venueName
				,mr.venueAddress
				,mr.venueCity
				,mr.venueState
				,mr.venueZip
				,mr.venueCounty
				,mr.PublicationTitle
				,mr.InsertionDate
		) as ranked
	) as hm
	INNER JOIN dbo.event_counties pub ON hm.PublicationTitle = pub.PublicationTitle
	INNER JOIN dbo.catalog cat ON pub.CountyName = cat.County AND pub.StateAbbr = cat.State
GROUP BY hm.PublicationTitle
		,cat.Region
		,pub.StateAbbr
		,pub.CountyName
		,hm.InsertionDate
		,cat.Brand
		,cat.CreativeName
		,cat.Bullet1
		,cat.Bullet2
		,cat.Bullet3
		,cat.Bullet4
		,cat.Bullet5
		,pub.TFN
		,cat.URL
		,cat.Disclaimer