/*
Title: Concurrent License Utilization by Time Bucket
Purpose: Determine peak/average concurrent usage over time by bucketing activity into fixed intervals.
Context: Distinct license counts can mislead; concurrency requires grouping events by time windows.
Approach (high level): Compute a bucketed interval timestamp (with optional nearest rounding) and aggregate counts per bucket and month.
Key techniques showcased: Time bucketing; nearest-rounding vs floor logic; aggregation patterns.
Notes on sanitization: Table/column names generalized.
*/

DECLARE @dateStart datetime = '2023-01-01'
DECLARE @dateEnd datetime = '2024-01-01'
DECLARE @minuteInterval INT = 15
DECLARE @secondNearestOffset INT = 0

SET @secondNearestOffset = @minuteInterval * 60 / 2

SELECT Format(interval,'yyyy-MM') as [Month]
	, avg(recordCount) avgRecords
	, max(recordCount) maxRecords
	, sum(recordCount) totalRecords
	, Avg(licenseCount) avgusers
	, max(licenseCount) maxDevices
FROM (
	SELECT dateadd(minute,datediff(minute,'1900-01-01',dateadd(second, @secondNearestOffset, record_datetime))/@minuteInterval*@minuteInterval,0) as interval
		,Count(DISTINCT license_id) as licenseCount
		,Count(*) as recordCount
	FROM dbo.transaction_logs
	WHERE record_datetime BETWEEN @dateStart AND @dateEnd
		AND user_id IS NOT NULL
	GROUP BY dateadd(minute, datediff(minute, '1900-01-01', dateadd(second, @minuteInterval*60/2, record_datetime))/@minuteInterval*@minuteInterval, 0)
	--ORDER BY 1
) t
GROUP BY Format(interval,'yyyy-MM')
ORDER BY 1