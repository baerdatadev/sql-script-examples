/*
Title: Date and Time Dimensions (DW)
Purpose: Create/populate date and time dimensions for a dimensional warehouse (date key patterns, calendar attributes).
Context: Standardized date/time keys simplify date calculations and rollups in BI/reporting.
Approach (high level): Stored procedure populates dim_Date for a range; time dimension populated as part of table creation.
Key techniques showcased: Dimensional modeling; date key generation (YYYYMMDD int); calendar attribute derivation.
Notes on sanitization: None needed beyond generalized schema naming if applicable.
*/

DROP PROCEDURE IF EXISTS dw.sp_populateDimDate
GO
CREATE PROCEDURE dw.sp_populateDimDate
	@startDate as datetime,
	@endDate as datetime
AS
	DECLARE @numDays int;
	SET @numDays = DATEDIFF(DAY,@startDate,DATEADD(DAY,1,@endDate));

	INSERT INTO dw.dim_Date
	SELECT CAST(CONVERT(VARCHAR(8),DATEADD(DAY,t.dayCount-1,@startDate),112) AS INT) --'date key'
				,Convert(date,DATEADD(DAY,t.dayCount-1,@startDate)) --'full date'
				,YEAR(DATEADD(DAY,t.dayCount-1,@startDate)) --'year'
				,DATEPART(qq,DATEADD(DAY,t.dayCount-1,@startDate)) --'quarter'
				,Concat('Quarter ',DATEPART(qq,DATEADD(DAY,t.dayCount-1,@startDate))) --'quarter Full'
				,Concat('Q',DATEPART(qq,DATEADD(DAY,t.dayCount-1,@startDate))) --'quarter abbr'
				,MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) --'month number'
				,DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) --'month full name'
				,CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3)) --'month abbrev name'
				,DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate)) --'week number'
				,Concat('Week ',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))) --'week number full'
				,Concat('wk ',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))) --'week number abbrev'
				,DATEPART(dy,DATEADD(DAY,t.dayCount-1,@startDate)) --'day of year'
				,DAY(DATEADD(DAY,t.dayCount-1,@startDate)) --'day of month'
				,CONCAT(DAY(DATEADD(DAY,t.dayCount-1,@startDate))
					,CASE WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (1,21,31) THEN 'st'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (2,22) THEN 'nd'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) IN (3,23) THEN 'rd'
						ELSE 'th' 
					END) --'day of month _nth'
				,DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) --'weekday number'
				,DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)) --'weekday full name'
				,CAST(DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)) AS char(3)) --'weekday abbrev name'
				,datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1 --'week of month Full Week'
				,datediff(week, dateadd(week, datediff(week, 0, dateadd(month, datediff(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)), 0), DATEADD(DAY,t.dayCount-1,@startDate) - 1) + 1 --'week of month First Day'
				
				,Concat(DATENAME(mm,datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))),' Week ',datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1) --'month week of month Full Week full'
				,Concat(Cast(DATENAME(mm,datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))) as char(3)),' wk ',datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1) --'month week of month Full Week abbrev'
				,Concat(Year(datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1),' ',DATENAME(mm,datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))),' Week ',datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1) --'year month week of month Full Week Full'
				,Concat(Year(datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1),' ',Cast(DATENAME(mm,datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))) as char(3)),' wk ',datepart(day, datediff(day, 0, DATEADD(DAY,t.dayCount-1,@startDate))/7 * 7)/7 + 1) --'year month week of month Full Week abbrev'
				
				,Concat(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)),' Week ',datediff(week, dateadd(week, datediff(week, 0, dateadd(month, datediff(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)), 0), DATEADD(DAY,t.dayCount-2,@startDate)) + 1) --'month week of month First Day full'
				,Concat(CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3)),' wk ',datediff(week, dateadd(week, datediff(week, 0, dateadd(month, datediff(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)), 0), DATEADD(DAY,t.dayCount-2,@startDate)) + 1) --'month week of month First Day abbrev'
				,Concat(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)),' Week ',datediff(week, dateadd(week, datediff(week, 0, dateadd(month, datediff(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)), 0), DATEADD(DAY,t.dayCount-2,@startDate)) + 1) --'year month week of month First Day full'
				,Concat(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3)),' wk ',datediff(week, dateadd(week, datediff(week, 0, dateadd(month, datediff(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)), 0), DATEADD(DAY,t.dayCount-2,@startDate)) + 1) --'year month week of month First Day abbrev'
				
				
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',DATEPART(qq,DATEADD(DAY,t.dayCount-1,@startDate)) ) --'year and quarter'
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' Q',DATEPART(qq,DATEADD(DAY,t.dayCount-1,@startDate)) ) --'year and quarter abbrev'
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',RIGHT(CONCAT('00',MONTH(DATEADD(DAY,t.dayCount-1,@startDate))),2)) --'year and month number'
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate))) --'year and month full name'
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3))) --'year and month abbrev name'
				,Format(CONVERT(date,DATEADD(DAY, (DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate))-1)*-1,DATEADD(DAY,t.dayCount-1,@startDate))),'yyyy MMMM d') --'year and month full name FIRST day of week'
				,Format(CONVERT(date,DATEADD(DAY, (DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate))-1)*-1,DATEADD(DAY,t.dayCount-1,@startDate))),'yyyy MMM d') --'year and month abbrev name FIRST day of week'
				
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',RIGHT(CONCAT('00',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))),2)) --'year and week'
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' wk ',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))) --'year and week abbrev'
				
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)),', ',DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)),' ',CONCAT(DAY(DATEADD(DAY,t.dayCount-1,@startDate))
					,CASE WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (1,21,31) THEN 'st'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (2,22) THEN 'nd'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) IN (3,23) THEN 'rd'
						ELSE 'th' 
					END)) -- FULL Year WeekdayName and MonthName and day of month 
				,CONCAT(YEAR(DATEADD(DAY,t.dayCount-1,@startDate)),' ',CAST(DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)) AS char(3)),', ',CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3)),' ',DAY(DATEADD(DAY,t.dayCount-1,@startDate))) -- ABBR Year WeekdayName and MonthName and day of month 
				,CONCAT(DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)),', ',DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)),' ',CONCAT(DAY(DATEADD(DAY,t.dayCount-1,@startDate))
					,CASE WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (1,21,31) THEN 'st'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) in (2,22) THEN 'nd'
						WHEN DAY(DATEADD(DAY,t.dayCount-1,@startDate)) IN (3,23) THEN 'rd'
						ELSE 'th' 
					END)) -- FULL WeekdayName and MonthName and day of month 
				,CONCAT(CAST(DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)) AS char(3)),', ',CAST(DATENAME(mm,DATEADD(DAY,t.dayCount-1,@startDate)) as char(3)),' ',DAY(DATEADD(DAY,t.dayCount-1,@startDate))) -- ABBR WeekdayName and MonthName and day of month 
				,CONCAT(RIGHT(CONCAT('00',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))),2),' ',DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate))) --'week and weekday number'
				,CONCAT(RIGHT(CONCAT('00',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))),2),' ',DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate))) --'week and weekday full name'
				,CONCAT(RIGHT(CONCAT('00',DATEPART(wk,DATEADD(DAY,t.dayCount-1,@startDate))),2),' ',CAST(DATENAME(dw,DATEADD(DAY,t.dayCount-1,@startDate)) AS char(3))) --'week and weekday abbrev name'
				,CONVERT(date,DATEADD(qq,DATEDIFF(qq,0,DATEADD(DAY,t.dayCount-1,@startDate)),0)) --'first day of quarter'
				,CONVERT(date,DATEADD (dd,-1, DATEADD(qq,DATEDIFF(qq,0,DATEADD(DAY,t.dayCount-1,@startDate))+1,0))) --'last day of quarter'
				,CONVERT(date,DATEADD(month, DATEDIFF(month, 0, DATEADD(DAY,t.dayCount-1,@startDate)), 0)) --'first day of month'
				,EOMONTH(DATEADD(DAY,t.dayCount-1,@startDate)) --'last day of month'
				,CONVERT(date,DATEADD(DAY, (DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate))-1)*-1,DATEADD(DAY,t.dayCount-1,@startDate))) --'first day of week'
				,CONVERT(date,DATEADD(DAY, (7-DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate))),DATEADD(DAY,t.dayCount-1,@startDate))) --'last day of week'
				,CASE WHEN DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 2 AND 6 THEN 1 ELSE 0 END --'is weekday'
				,CASE WHEN DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) IN (1,7) THEN 1 ELSE 0 END --'is weekend'
				,CASE 
					-- 1st occurs between 1-7, 2nd occurs between 8-14, 3rd occurs between 15-21, 4th occurs between 22-28
					-- Compare the month, day (or nth day) and day of the week
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 31 THEN 1 --'New Year''s Eve' --Dec 31
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 1 --'New Year''s Day' -- Jan 1
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 1 --'Civil Right''s Day' --3rd Monday in Jan
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 2 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 1 --'President''s Day' -- 3rd Monday in Feb
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 1 --'Mother''s Day' -- 2nd Sunday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 25 AND 31 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 1 --'Memorial Day' --Last Monday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 6 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 1 --'Father''s Day' -- 3rd Sunday in June
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 7 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 4 THEN 1 --'Independence Day' -- July 4
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 9 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 1 AND 7 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 1 --'Labor Day' --1st Monday in Sept
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 10 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 1 --'Columbus Day' --2nd Monday in Oct
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 THEN 1 --'Veterans'' Day' -- Nov 11
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 5 THEN 1 --'Thanksgiving Day' --4th Thursday in Nov
					WHEN MONTH(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 1 --'Black Friday' --Day after 4th Thursday
					WHEN MONTH(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 1 --'Cyber Monday' --Monday after 4th Thursday
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 24 THEN 1 --'Christmas Eve'
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 25 THEN 1 --'Christmas Day'
				ELSE 0
				END -- 'is holiday'
				,CASE 
					-- 1st occurs between 1-7, 2nd occurs between 8-14, 3rd occurs between 15-21, 4th occurs between 22-28
					-- Compare the month, day (or nth day) and day of the week
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 31 THEN 'Minor' --'New Year''s Eve' --Dec 31
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'Major' --'New Year''s Day' -- Jan 1
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Minor' --'Civil Right''s Day' --3rd Monday in Jan
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 2 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Minor' --'President''s Day' -- 3rd Monday in Feb
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'Minor' --'Mother''s Day' -- 2nd Sunday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 25 AND 31 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Major' --'Memorial Day' --Last Monday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 6 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'Minor' --'Father''s Day' -- 3rd Sunday in June
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 7 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 4 THEN 'Major' --'Independence Day' -- July 4
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 9 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 1 AND 7 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Major' --'Labor Day' --1st Monday in Sept
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 10 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Minor' --'Columbus Day' --2nd Monday in Oct
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 THEN 'Minor' --'Veterans'' Day' -- Nov 11
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 5 THEN 'Major' --'Thanksgiving Day' --4th Thursday in Nov
					WHEN MONTH(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 'Minor' --'Black Friday' --Day after 4th Thursday
					WHEN MONTH(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 'Minor' --'Cyber Monday' --Monday after 4th Thursday
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 24 THEN 'Minor' --'Christmas Eve'
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 25 THEN 'Major' --'Christmas Day'
				END -- 'holiday name'
				,CASE 
					-- 1st occurs between 1-7, 2nd occurs between 8-14, 3rd occurs between 15-21, 4th occurs between 22-28
					-- Compare the month, day (or nth day) and day of the week
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 31 THEN 'New Year''s Eve' --Dec 31
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'New Year''s Day' -- Jan 1
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 1 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Civil Right''s Day' --3rd Monday in Jan
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 2 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'President''s Day' -- 3rd Monday in Feb
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'Mother''s Day' -- 2nd Sunday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 5 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 25 AND 31 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Memorial Day' --Last Monday in May
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 6 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 15 AND 21 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 1 THEN 'Father''s Day' -- 3rd Sunday in June
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 7 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 4 THEN 'Independence Day' -- July 4
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 9 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 1 AND 7 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Labor Day' --1st Monday in Sept
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 10 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 8 AND 14 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 2 THEN 'Columbus Day' --2nd Monday in Oct
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 THEN 'Veterans'' Day' -- Nov 11
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 11 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DAY,t.dayCount-1,@startDate)) = 5 THEN 'Thanksgiving Day' --4th Thursday in Nov
					WHEN MONTH(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-1,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 'Black Friday' --Day after 4th Thursday
					WHEN MONTH(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 11 and DAY(DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) BETWEEN 22 AND 28 AND DATEPART(dw,DATEADD(DD,-4,DATEADD(DAY,t.dayCount-1,@startDate))) = 5 THEN 'Cyber Monday' --Monday after 4th Thursday
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 24 THEN 'Christmas Eve'
					WHEN MONTH(DATEADD(DAY,t.dayCount-1,@startDate)) = 12 and DAY(DATEADD(DAY,t.dayCount-1,@startDate)) = 25 THEN 'Christmas Day'
				END -- 'holiday name'
	FROM 
		(
		SELECT TOP (@numDays) CONVERT(int,ROW_NUMBER() OVER (ORDER BY a.name)) dayCount
		FROM sys.all_objects a
			,sys.all_objects b
		) t;

GO
-- Setup Date Dimension
BEGIN
	IF NOT EXISTS (SELECT * FROM sysobjects WHERE id = object_id(N'dw.dim_Date') and OBJECTPROPERTY(id,N'IsTable')=1)
	BEGIN
		CREATE TABLE dw.dim_Date (
			DateKey int NOT NULL PRIMARY KEY
			,FullDate date DEFAULT NULL
			,Year int NULL
			,Quarter int NULL
			,Quarter_Full varchar(10) NULL
			,Quarter_Abbr varchar(10) NULL
			,MonthNum int NULL
			,MonthName_Full varchar(10)
			,MonthName_Abbr varchar(5)
			,WeekOfYear int NULL
			,WeekOfYear_Full varchar(10) NULL
			,WeekOfYear_Abbr varchar(10) NULL
			,DayOfYear int NULL
			,DayOfMonth int NULL
			,DayOfMonth_Nth varchar(5)
			,WeekdayNum int NULL
			,WeekdayName_Full varchar(10)
			,WeekdayName_Abbr varchar(5)
			,WeekOfMonth_FullWeek int NULL
			,WeekOfMonth_FirstDay int NULL
			,MonthName_WeekOfMonth_FullWeek_Full varchar(25) NULL
			,MonthName_WeekOfMonth_FullWeek_Abbr varchar(15) NULL
			,MonthName_WeekOfMonth_FirstDay_Full varchar(25) NULL
			,MonthName_WeekOfMonth_FirstDay_Abbr varchar(15) NULL
			,Year_MonthName_WeekOfMonth_FullWeek_Full varchar(30) NULL
			,Year_MonthName_WeekOfMonth_FullWeek_Abbr varchar(20) NULL
			,Year_MonthName_WeekOfMonth_FirstDay_Full varchar(30) NULL
			,Year_MonthName_WeekOfMonth_FirstDay_Abbr varchar(20) NULL
			,Year_Quarter varchar(10)
			,Year_Quarter_Abbr varchar(10)
			,Year_MonthNum varchar(10)
			,Year_MonthName_Full varchar(20)
			,Year_MonthName_Abbr varchar(20)
			,Year_MonthName_FirstDayOfWeek_Full varchar(20)
			,Year_MonthName_FirstDayOfWeek_Abbr varchar(20)
			,Year_WeekOfYear varchar(20)
			,Year_WeekOfYear_Abbr varchar(20)
			,Year_WeekdayName_MonthName_Day_Full varchar(30)
			,Year_WeekdayName_MonthName_Day_Abbr varchar(25)
			,WeekdayName_MonthName_Day_Full varchar(25)
			,WeekdayName_MonthName_Day_Abbr varchar(25)
			,Week_WeekdayNum varchar(20)
			,Week_WeekdayName_Full varchar(20)
			,Week_WeekdayName_Abbr varchar(20)
			,FirstDayOfQuarter date NULL
			,LastDayOfQuarter date NULL
			,FirstDayOfMonth date NULL
			,LastDayOfMonth date NULL
			,FirstDayOfWeek date NULL
			,LastDayOfWeek date NULL
			,IsWeekday bit
			,IsWeekend bit
			,IsHoliday bit
			,HolidayType_Name varchar(50)
			,HolidayName varchar(50)
		);

		INSERT INTO dw.dim_Date (DateKey,FullDate,Year,Quarter,MonthNum,MonthName_Full,MonthName_Abbr,WeekOfYear,DayOfYear,DayOfMonth,DayOfMonth_Nth,WeekdayNum,WeekdayName_Full,WeekdayName_Abbr,WeekOfMonth_FullWeek,WeekOfMonth_FirstDay,Year_Quarter,Year_MonthNum,Year_MonthName_Full,Year_MonthName_Abbr,Year_WeekOfYear,Week_WeekdayNum,Week_WeekdayName_Full,Week_WeekdayName_Abbr,FirstDayOfQuarter,LastDayOfQuarter,FirstDayOfMonth,LastDayOfMonth,FirstDayOfWeek,LastDayOfWeek,IsWeekday,IsWeekend,IsHoliday,HolidayType_Name,HolidayName)
		VALUES (-1,'1900-01-01',-1,-1,-1,'Not Set','NoSet',-1,-1,-1,'NoSet',-1,'Not Set','NoSet',-1,-1,'Not Set','Not Set','Not Set','Not Set','Not Set','Not Set','Not Set','Not Set'
			,'1900-01-01','1900-01-01','1900-01-01','1900-01-01','1900-01-01','1900-01-01',null,null,null,'Not Set','Not Set')

		EXEC dw.sp_populateDimDate '2010-01-01','2030-12-31';
	END
END
	
-- Setup Time Dimension
BEGIN	
	IF NOT EXISTS (SELECT * FROM sysobjects WHERE id = object_id(N'dw.dim_Time') and OBJECTPROPERTY(id,N'IsTable')=1)
	BEGIN
		CREATE TABLE dw.dim_Time (
			TimeKey int NOT NULL PRIMARY KEY
			,HourNum int null
			,HourTime_12 char(5) null
			,HourTime_12_AmPm char(8) NULL
			,HourTime_12_AmPm_lower char(8) NULL
			,HourTime_24 char(5) null
			,AmPm char(2) NULL
			,AmPm_lower char(2) NULL
			,HalfHourNum int NULL
			,HalfHourTime_12 char(5) NULL
			,HalfHourTime_12_AmPm char(8) NULL
			,HalfHourTime_12_AmPm_lower char(8) NULL
			,HalfHourTime_24 char(5) NULL
			,QuarterHourNum int NULL
			,QuarterHourTime_12 char(5) NULL
			,QuarterHourTime_12_AmPm char(8) null
			,QuarterHourTime_12_AmPm_lower char(8) null
			,QuarterHourTime_24 char(5) NULL
			,MinuteNum int null
			,MinuteTime_12 char(5) null
			,MinuteTime_12_AmPm char(8) null
			,MinuteTime_12_AmPm_lower char(8) null
			,MinuteTime_24 char(5) null
			,DayPart varchar(10) NULL
			,DayPart_Hours varchar(20) NULL
			,DayPart_EarlyLate varchar(15) NULL
			,DayPart_EarlyLate_Hours varchar(25) NULL
			 
		);

		INSERT INTO dw.dim_Time (TimeKey,HourNum,HourTime_12,HourTime_12_AmPm,HourTime_12_AmPm_Lower,HourTime_24,AmPm,AmPm_lower
											,HalfHourNum,HalfHourTime_12,HalfHourTime_12_AmPm,HalfHourTime_12_AmPm_Lower,HalfHourTime_24
											,QuarterHourNum,QuarterHourTime_12,QuarterHourTime_12_AmPm,QuarterHourTime_12_AmPm_Lower,QuarterHourTime_24
											,MinuteNum,MinuteTime_12,MinuteTime_12_AmPm,MinuteTime_12_AmPm_Lower,MinuteTime_24
											,DayPart,DayPart_Hours,DayPart_EarlyLate,DayPart_EarlyLate_Hours)
		VALUES (-1,-1,'NoSet','Not Set','Not Set','NoSet','xx','xx'
						,-1,'NoSet','Not Set','Not Set','NoSet'
						,-1,'NoSet','Not Set','Not Set','NoSet'
						,-1,'NoSet','Not Set','Not Set','NoSet'
						,'Not Set','Not Set','Not Set','Not Set');

		INSERT INTO dw.dim_Time
		SELECT
			CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HHmm') as int) --'time key'
			,CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) --'hour number'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'hh:00') --'hour 12'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'h tt') --'hour 12 ampm'
			,Lower(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'h tt')) --'hour 12 ampm lower'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH:00') --'hour 24'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'tt') --'am pm'
			,Lower(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'tt')) --'am pm lower'
			,CAST(FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 30 * 30, 0),'mm') as int) --'30 min'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 30 * 30, 0),'hh:mm') --'30 min 12'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 30 * 30, 0),'h:mm tt') --'30 min 12 ampm'
			,Lower(FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 30 * 30, 0),'h:mm tt')) --'30 min 12 ampm lower'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 30 * 30, 0),'HH:mm') --'30 min 24'
			,CAST(FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 15 * 15, 0),'mm') as int) --'15 min'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 15 * 15, 0),'hh:mm') --'15 min 12'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 15 * 15, 0),'h:mm tt') --'15 min 12 ampm'
			,Lower(FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 15 * 15, 0),'h:mm tt')) --'15 min 12 ampm lower'
			,FORMAT(dateadd(minute, datediff(minute,0,DATEADD(MINUTE,t.dayCount-1,'00:00:00')) / 15 * 15, 0),'HH:mm') --'15 min 24'
			,CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'mm') as int) --'minute number'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'hh:mm') --'minute 12'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'h:mm tt') --'minute 12 ampm'
			,Lower(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'h:mm tt')) --'minute 12 ampm lower'
			,FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH:mm') --'minute 24'
			,CASE WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 6 AND 11 THEN 'Morning'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 12 AND 17 THEN 'Afternoon'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 18 AND 23 THEN 'Evening'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 0 AND 5 THEN 'Night'
				END	--'day part'
			,CASE WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 6 AND 11 THEN 'Morning (6-11)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 12 AND 17 THEN 'Afternoon (12-17)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 18 AND 23 THEN 'Evening (18-23)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 0 AND 5 THEN 'Night (0-5)'
				END	--'day part'
			,CASE WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 6 AND 8 THEN 'Early Morning'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 9 AND 11 THEN 'Late Morning'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 12 AND 14 THEN 'Early Afternoon'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 15 AND 17 THEN 'Late Afternoon'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 18 AND 20 THEN 'Early Evening'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 21 AND 23 THEN 'Late Evening'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 0 AND 2 THEN 'Early Night'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 3 AND 5 THEN 'Late Night'
				END	--'day part'
			,CASE WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 6 AND 8 THEN 'Early Morning (6-8)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 9 AND 11 THEN 'Late Morning (9-11)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 12 AND 14 THEN 'Early Afternoon (12-14)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 15 AND 17 THEN 'Late Afternoon (15-17)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 18 AND 20 THEN 'Early Evening (18-20)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 21 AND 23 THEN 'Late Evening (21-23)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 0 AND 2 THEN 'Early Night (0-2)'
				WHEN CAST(FORMAT(DATEADD(MINUTE,t.dayCount-1,'00:00:00'),'HH') as int) BETWEEN 3 AND 5 THEN 'Late Night (3-5)'
				END	--'day part' 
		FROM 
			(
			SELECT TOP (1440) CONVERT(int,ROW_NUMBER() OVER (ORDER BY a.name)) dayCount
			FROM sys.all_objects a
				,sys.all_objects b
			) t;
	END
END