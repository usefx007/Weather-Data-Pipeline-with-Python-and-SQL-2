/*
    03_backfill_city_coordinates.sql : non-destructive coordinate backfill

    Populates NULL latitude/longitude values in dbo.cities using the verified
    coordinates defined in extraction/config.py.
    Safe to run repeatedly: only rows with NULL coordinates are updated;
    existing non-NULL coordinates are left untouched.
*/
USE [WeatherDataWarehouse];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

BEGIN TRY
    BEGIN TRANSACTION;

    UPDATE c
    SET
        c.latitude  = COALESCE(c.latitude,  src.latitude),
        c.longitude = COALESCE(c.longitude, src.longitude)
    FROM dbo.cities AS c
    INNER JOIN (VALUES
        ('cairo',      CAST(30.044400 AS DECIMAL(9,6)), CAST(31.235700 AS DECIMAL(9,6))),
        ('alexandria', CAST(31.200100 AS DECIMAL(9,6)), CAST(29.918700 AS DECIMAL(9,6))),
        ('mansoura',   CAST(31.040900 AS DECIMAL(9,6)), CAST(31.378500 AS DECIMAL(9,6))),
        ('aswan',      CAST(24.088900 AS DECIMAL(9,6)), CAST(32.899800 AS DECIMAL(9,6))),
        ('port_said',  CAST(31.265300 AS DECIMAL(9,6)), CAST(32.301900 AS DECIMAL(9,6)))
    ) AS src (city_key, latitude, longitude)
        ON c.city_key = src.city_key
    WHERE c.latitude IS NULL OR c.longitude IS NULL;

    COMMIT TRANSACTION;
    PRINT 'City coordinates backfill completed successfully.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
