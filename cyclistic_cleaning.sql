-- ============================================================
-- Cyclistic SQL Project: Cleaning 3.49 Million Rides in BigQuery
-- Author: Chris Orona
--
-- Source : 12 monthly CSV files (April 2020 - March 2021),
--          uploaded to Cloud Storage and loaded into BigQuery
--          as cyclistic.trips_all (3,489,748 rows).
-- Output : cyclistic.trips_cleaned (3,426,553 valid rides),
--          plus small summary tables exported for Tableau.
--
-- Why SQL first? The raw files were too large to work with
-- comfortably in Tableau, so the combining, checking, and
-- cleaning happened in BigQuery before any chart was built.
-- ============================================================


-- ------------------------------------------------------------
-- STEP 1: Check the raw data before trusting it
-- Count every row, count distinct ride IDs (a gap between the
-- two numbers means duplicates exist), and confirm the key
-- fields needed for analysis are not missing.
-- Result: 3,489,748 rows vs. 3,489,539 distinct ride_id
-- values, with no missing member types or dates.
-- ------------------------------------------------------------
SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT ride_id) AS distinct_ride_ids,
  COUNTIF(member_casual IS NULL) AS missing_member_type,
  COUNTIF(started_at IS NULL OR ended_at IS NULL) AS missing_dates,
  MIN(started_at) AS first_ride,
  MAX(started_at) AS last_ride
FROM `cyclistic.trips_all`;


-- ------------------------------------------------------------
-- STEP 2: Build the cleaned table
-- Rules applied here:
--   * Keep one row per ride_id (deduplicate).
--   * Drop rows missing an ID, member type, or timestamps.
--   * Keep only plausible rides: 1 minute to 24 hours.
--     Shorter trips are likely false starts or docking
--     errors; longer ones are likely lost or unreturned bikes.
--   * Add ride_length_minutes so duration analysis does not
--     have to recalculate it in every query.
-- Result: 63,195 rows removed (1.8%), 3,426,553 rides kept.
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `cyclistic.trips_cleaned` AS
SELECT
  * EXCEPT (rn),  -- drop the helper row-number column
  TIMESTAMP_DIFF(ended_at, started_at, MINUTE) AS ride_length_minutes
FROM (
  SELECT
    *,
    -- Number each copy of a ride_id; rn = 1 is the keeper.
    ROW_NUMBER() OVER (
      PARTITION BY ride_id
      ORDER BY started_at
    ) AS rn
  FROM `cyclistic.trips_all`
  WHERE ride_id IS NOT NULL
    AND member_casual IS NOT NULL
    AND started_at IS NOT NULL
    AND ended_at IS NOT NULL
    -- 1,440 minutes = 24 hours, the maximum valid ride.
    AND TIMESTAMP_DIFF(ended_at, started_at, MINUTE) BETWEEN 1 AND 1440
)
WHERE rn = 1;  -- keep only the first copy of each ride


-- ------------------------------------------------------------
-- STEP 3: Verify the cleaned data and get the headline result
-- One row per rider type: ride count, share of all rides,
-- and average ride length. This is where the core finding
-- first appeared - casual rides average about 2.4x longer.
-- ------------------------------------------------------------
SELECT
  member_casual,
  COUNT(*) AS rides,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_rides,
  ROUND(AVG(ride_length_minutes), 2) AS avg_ride_minutes
FROM `cyclistic.trips_cleaned`
GROUP BY member_casual
ORDER BY rides DESC;
-- Annual members: 2,018,918 rides (58.9%), 15.36 min average
-- Casual riders : 1,407,635 rides (41.1%), 36.32 min average


-- ------------------------------------------------------------
-- STEP 4: Build small summary tables for Tableau
-- Instead of handing Tableau millions of rows, aggregate in
-- BigQuery and export summaries (by month, day of week, hour,
-- and bike type) as CSVs. Every chart then opens instantly.
-- Note the DATE_TRUNC below: keeping a real month_date means
-- April 2020 - March 2021 sorts chronologically in Tableau,
-- instead of January-to-December calendar order.
-- ------------------------------------------------------------
SELECT
  member_casual,
  DATE_TRUNC(DATE(started_at), MONTH) AS ride_month,
  COUNT(*) AS rides,
  ROUND(AVG(ride_length_minutes), 2) AS avg_ride_minutes
FROM `cyclistic.trips_cleaned`
GROUP BY member_casual, ride_month
ORDER BY ride_month, member_casual;
