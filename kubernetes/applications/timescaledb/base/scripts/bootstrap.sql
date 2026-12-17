-- Runs once via spec.bootstrap.initdb.postInitApplicationSQLRefs at cluster init.
-- Schema evolution after this point requires a migration Job (or manual psql) AND
-- mirroring the change back into this file so a fresh cluster lands at the
-- same schema.

-- CNPG runs this script as the superuser `postgres`, which the extensions need.
CREATE EXTENSION IF NOT EXISTS timescaledb;
-- TimescaleDB Toolkit — stats_agg / percentile_agg / rollup. Without the
-- z-score baselines nothing uses it; kept for the rebuilt detection.
CREATE EXTENSION IF NOT EXISTS timescaledb_toolkit;

-- The rest runs as the database owner: TimescaleDB 2.32.2+ refuses a superuser's job in a database a non-superuser owns.
SET ROLE homelab;

-- =========================================================
-- KNX (xknx-bridge → knx.<main>.<middle>.<sub>)
-- Own bridge, schema is under our control.
-- =========================================================
CREATE TABLE knx (
    time        TIMESTAMPTZ      NOT NULL,
    ga          TEXT             NOT NULL,
    knx_main    SMALLINT         NOT NULL,
    knx_middle  SMALLINT         NOT NULL,
    knx_sub     SMALLINT         NOT NULL,
    knx_name    TEXT             NOT NULL,
    dpt         TEXT             NOT NULL,
    value       DOUBLE PRECISION NOT NULL,
    PRIMARY KEY (time, ga)
);
SELECT create_hypertable('knx', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON knx (knx_name, time DESC);
CREATE INDEX ON knx (knx_main, knx_middle, knx_sub, time DESC);

CREATE MATERIALIZED VIEW knx_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, ga, knx_name,
       first(value, time) AS first_value, last(value, time) AS last_value,
       avg(value) AS avg_value, min(value) AS min_value, max(value) AS max_value,
       count(*) AS sample_count
FROM knx GROUP BY bucket, ga, knx_name WITH NO DATA;

-- Appliance power channels (`%Stromwert`) get a mode-aware hourly rollup so
-- the bursty on/off load doesn't poison hourly statistics. `idle_floor`
-- (the hourly min) is the standby draw, feeding the standby-drift fault;
-- `on_samples` counts samples above the standby valley (~100 native units;
-- observed standby floors top out ~55), feeding the appliance-runtime fault.
-- A single fixed threshold is robust here only because the standby↔operation
-- gap is huge for these loads.
CREATE MATERIALIZED VIEW knx_appliance_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, ga, knx_name,
       min(value)                          AS idle_floor,
       count(*) FILTER (WHERE value > 100) AS on_samples,
       count(*)                            AS total_samples
FROM knx
WHERE knx_name LIKE '%Stromwert'
GROUP BY bucket, ga, knx_name WITH NO DATA;

-- DPT-16 character strings (status texts) from the same telegrams, which
-- `value` cannot hold; knx and knx_1h stay numeric. knx_text_1h keeps the
-- last text of each hour past the raw retention, as knx_1h does for values.
CREATE TABLE knx_text (
    time        TIMESTAMPTZ      NOT NULL,
    ga          TEXT             NOT NULL,
    knx_main    SMALLINT         NOT NULL,
    knx_middle  SMALLINT         NOT NULL,
    knx_sub     SMALLINT         NOT NULL,
    knx_name    TEXT             NOT NULL,
    dpt         TEXT             NOT NULL,
    text        TEXT             NOT NULL,
    PRIMARY KEY (time, ga)
);
SELECT create_hypertable('knx_text', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON knx_text (knx_name, time DESC);
CREATE INDEX ON knx_text (knx_main, knx_middle, knx_sub, time DESC);

CREATE MATERIALIZED VIEW knx_text_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, ga, knx_name,
       last(text, time) AS last_text
FROM knx_text GROUP BY bucket, ga, knx_name WITH NO DATA;

-- =========================================================
-- SolarEdge Inverter (solaredge-{1,2}.modbus.inverter)
-- Hot-path columns from energy-inverter dashboard.
-- =========================================================
CREATE TABLE solaredge_inverter (
    time               TIMESTAMPTZ      NOT NULL,
    inverter_id        SMALLINT         NOT NULL,
    ac_power_actual    DOUBLE PRECISION,
    ac_current_actual  DOUBLE PRECISION,
    ac_voltage_l1      DOUBLE PRECISION,
    ac_frequency       DOUBLE PRECISION,
    dc_power           DOUBLE PRECISION,
    dc_current         DOUBLE PRECISION,
    dc_voltage         DOUBLE PRECISION,
    energytotal        DOUBLE PRECISION,
    temperature        DOUBLE PRECISION,
    status             SMALLINT,
    ac_current_l1      DOUBLE PRECISION,
    ac_current_l2      DOUBLE PRECISION,
    ac_current_l3      DOUBLE PRECISION,
    ac_voltage_l2      DOUBLE PRECISION,
    ac_voltage_l3      DOUBLE PRECISION,
    ac_power_apparent  DOUBLE PRECISION,
    ac_power_factor    DOUBLE PRECISION,
    ac_power_reactive  DOUBLE PRECISION,
    PRIMARY KEY (time, inverter_id)
);
SELECT create_hypertable('solaredge_inverter', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON solaredge_inverter (inverter_id, time DESC);

CREATE MATERIALIZED VIEW solaredge_inverter_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, inverter_id,
       avg(ac_power_actual) AS ac_power_avg,
       max(ac_power_actual) AS ac_power_max,
       last(energytotal, time) AS energytotal_last,
       avg(temperature) AS temperature_avg,
       max(temperature) AS temperature_max,
       count(*) AS sample_count
FROM solaredge_inverter GROUP BY bucket, inverter_id WITH NO DATA;

-- =========================================================
-- SolarEdge Powerflow (solaredge-{1,2}.powerflow)
-- =========================================================
CREATE TABLE solaredge_powerflow (
    time                             TIMESTAMPTZ      NOT NULL,
    inverter_id                      SMALLINT         NOT NULL,
    pv_production                    DOUBLE PRECISION,
    grid_power                       DOUBLE PRECISION,
    grid_consumption                 DOUBLE PRECISION,
    grid_delivery                    DOUBLE PRECISION,
    battery_charge                   DOUBLE PRECISION,
    battery_discharge                DOUBLE PRECISION,
    consumer_total                   DOUBLE PRECISION,
    consumer_house                   DOUBLE PRECISION,
    consumer_evcharger               DOUBLE PRECISION,
    inverter_power                   DOUBLE PRECISION,
    inverter_dc_power                DOUBLE PRECISION,
    battery_power                    DOUBLE PRECISION,
    consumer_inverter                DOUBLE PRECISION,
    consumer_used_battery_production DOUBLE PRECISION,
    consumer_used_pv_production      DOUBLE PRECISION,
    consumer_used_production         DOUBLE PRECISION,
    inverter_battery_ac_output       DOUBLE PRECISION,
    inverter_pv_ac_output            DOUBLE PRECISION,
    inverter_consumption             DOUBLE PRECISION,
    inverter_production              DOUBLE PRECISION,
    PRIMARY KEY (time, inverter_id)
);
SELECT create_hypertable('solaredge_powerflow', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON solaredge_powerflow (inverter_id, time DESC);

-- No battery installed → battery_charge/discharge are always 0; the original
-- battery_net_avg column was dropped from the live CAGG. consumer_total_max/sum
-- were added directly on the live cluster for peak-load / daily-cumulative
-- dashboards; mirroring here so a fresh initdb lands at the same schema.
CREATE MATERIALIZED VIEW solaredge_powerflow_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, inverter_id,
       avg(pv_production) AS pv_production_avg,
       max(pv_production) AS pv_production_max,
       avg(grid_power) AS grid_power_avg,
       avg(grid_consumption) AS grid_consumption_avg,
       avg(grid_delivery) AS grid_delivery_avg,
       avg(consumer_used_pv_production) AS consumer_used_pv_production_avg,
       avg(battery_charge) AS battery_charge_avg,
       avg(consumer_used_battery_production) AS consumer_used_battery_production_avg,
       avg(consumer_total) AS consumer_total_avg,
       max(consumer_total) AS consumer_total_max,
       sum(consumer_total) AS consumer_total_sum,
       count(*) AS sample_count
FROM solaredge_powerflow GROUP BY bucket, inverter_id WITH NO DATA;

-- =========================================================
-- SolarEdge Battery (solaredge-{1,2}.modbus.battery)
-- Dormant until a storage unit is connected — solaredge2mqtt only emits the
-- modbus.battery topic once a battery is present, so this table stays empty
-- until then. Column set follows the solaredge2mqtt SunSpec battery model;
-- verify field names against a live event at connect time.
-- =========================================================
CREATE TABLE solaredge_battery (
    time             TIMESTAMPTZ      NOT NULL,
    inverter_id      SMALLINT         NOT NULL,
    state_of_charge  DOUBLE PRECISION,
    state_of_health  DOUBLE PRECISION,
    power            DOUBLE PRECISION,
    current          DOUBLE PRECISION,
    voltage          DOUBLE PRECISION,
    temperature      DOUBLE PRECISION,
    status           SMALLINT,
    PRIMARY KEY (time, inverter_id)
);
SELECT create_hypertable('solaredge_battery', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON solaredge_battery (inverter_id, time DESC);

CREATE MATERIALIZED VIEW solaredge_battery_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, inverter_id,
       avg(state_of_charge) AS soc_avg,
       min(state_of_charge) AS soc_min,
       max(state_of_charge) AS soc_max,
       avg(power) AS power_avg,
       count(*) AS sample_count
FROM solaredge_battery GROUP BY bucket, inverter_id WITH NO DATA;

-- =========================================================
-- SolarEdge Forecast (solaredge-{1,2}.forecast)
-- solaredge2mqtt's own PV forecast: each publish (every 10 min) carries the
-- expected energy of every hour of today and tomorrow. Every publish is kept,
-- one row per hour, so a comparison chooses its own lead time. 90 days, as
-- the table forecast keeps Forecast.Solar.
-- =========================================================
CREATE TABLE solaredge_forecast (
    time          TIMESTAMPTZ NOT NULL,
    inverter_id   SMALLINT    NOT NULL,
    forecast_for  TIMESTAMPTZ NOT NULL,
    energy_wh     INTEGER     NOT NULL,
    PRIMARY KEY (time, inverter_id, forecast_for)
);
SELECT create_hypertable('solaredge_forecast', 'time', chunk_time_interval => INTERVAL '7 days');
CREATE INDEX ON solaredge_forecast (inverter_id, forecast_for, time DESC);
ALTER TABLE solaredge_forecast SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'inverter_id',
    timescaledb.compress_orderby = 'time DESC, forecast_for');
SELECT add_compression_policy('solaredge_forecast', INTERVAL '7 days');
SELECT add_retention_policy('solaredge_forecast', INTERVAL '90 days');

-- =========================================================
-- SolarEdge Module (solaredge-1.monitoring.module.<serial>)
-- The portal path: solaredge2mqtt's monitoring service reads every
-- module's energy so far today (Wh) off the SolarEdge portal every
-- 15 minutes. `inverter_serial` is in the portal's form, the one
-- site.yaml ties a plane to.
-- =========================================================
CREATE TABLE solaredge_module (
    time             TIMESTAMPTZ      NOT NULL,
    serial           TEXT             NOT NULL,
    name             TEXT,
    inverter_serial  TEXT,
    string           TEXT,
    energy_wh        DOUBLE PRECISION,
    PRIMARY KEY (time, serial)
);
SELECT create_hypertable('solaredge_module', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON solaredge_module (serial, time DESC);

CREATE MATERIALIZED VIEW solaredge_module_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, serial,
       max(energy_wh) AS energy_wh_max,
       last(inverter_serial, time) AS inverter_serial_last,
       last(name, time) AS name_last,
       count(*) AS sample_count
FROM solaredge_module GROUP BY bucket, serial WITH NO DATA;

-- =========================================================
-- EMS-ESP (6 topics: boiler_data, boiler_data_dhw, thermostat_data,
-- thermostat_data_hc1, thermostat_data_dhw, mixer_data_hc1)
-- Typed columns = the fields dashboards and queries read; the full payload lives in the parquet archive.
-- Per row only one topic is populated → most columns are NULL (cheap in column store).
-- =========================================================
CREATE TABLE ems_esp (
    time              TIMESTAMPTZ      NOT NULL,
    topic             TEXT             NOT NULL,
    -- Temperatures / pressures / flows
    curflowtemp       DOUBLE PRECISION,
    rettemp           DOUBLE PRECISION,
    outdoortemp       DOUBLE PRECISION,
    switchtemp        DOUBLE PRECISION,
    syspress          DOUBLE PRECISION,
    curtemp           DOUBLE PRECISION,
    curflow           DOUBLE PRECISION,
    setflowtemp       DOUBLE PRECISION,
    flowsettemp       DOUBLE PRECISION,
    flowtemphc        DOUBLE PRECISION,
    settemp           DOUBLE PRECISION,
    -- Burner power
    curburnpow        DOUBLE PRECISION,
    -- 0/1 flags as SMALLINT (cheap, simpler than BOOL for CAGG arithmetic)
    charging          SMALLINT,
    heatingactive     SMALLINT,
    heatingpump       SMALLINT,
    valvestatus       SMALLINT,
    pumpstatus        SMALLINT,
    -- Setpoints / modes
    seltemp           DOUBLE PRECISION,
    comforttemp       DOUBLE PRECISION,
    ecotemp           DOUBLE PRECISION,
    manualtemp        DOUBLE PRECISION,
    reducetemp        DOUBLE PRECISION,
    noreducetemp      DOUBLE PRECISION,
    tempautotemp      DOUBLE PRECISION,
    targetflowtemp    DOUBLE PRECISION,
    selflowtemp       DOUBLE PRECISION,
    selburnpow        DOUBLE PRECISION,
    flowtempoffset    DOUBLE PRECISION,
    -- Energy / counters
    nompower          DOUBLE PRECISION,
    nrg               DOUBLE PRECISION,
    nrgheat           DOUBLE PRECISION,
    nrgtotal          DOUBLE PRECISION,
    ubauptime         DOUBLE PRECISION,
    -- Burner / heating
    burngas           SMALLINT,
    burngas2          SMALLINT,
    ignwork           DOUBLE PRECISION,
    fanwork           DOUBLE PRECISION,
    oilpreheat        SMALLINT,
    threewayvalve     SMALLINT,
    circ              SMALLINT,
    -- DHW / sanitary
    disinfecting      SMALLINT,
    activated         SMALLINT,
    tapwateractive    SMALLINT,
    storagetemp1      DOUBLE PRECISION,
    -- Service
    servicecodenumber DOUBLE PRECISION,
    -- Heating circuit settings and active mode (thermostat_data_hc1), damped outdoor temperature (thermostat_data)
    mode              TEXT,
    modetype          TEXT,
    program           TEXT,
    reducemode        TEXT,
    controlmode       TEXT,
    heatingtype       TEXT,
    designtemp        DOUBLE PRECISION,
    baseflowtemp      DOUBLE PRECISION,
    maxflowtemp       DOUBLE PRECISION,
    offsettemp        DOUBLE PRECISION,
    summertemp        DOUBLE PRECISION,
    dampedoutdoortemp DOUBLE PRECISION,
    -- Boiler settings and pump modulation (boiler_data)
    boilhyston        DOUBLE PRECISION,
    boilhystoff       DOUBLE PRECISION,
    burnminperiod     DOUBLE PRECISION,
    heatingtemp       DOUBLE PRECISION,
    heatingpumpmod    DOUBLE PRECISION
);
SELECT create_hypertable('ems_esp', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON ems_esp (topic, time DESC);
-- Idempotency for redpanda-connect ingest: same (time, topic) means same
-- source NATS message — replay after a consumer reset must not duplicate.
CREATE UNIQUE INDEX IF NOT EXISTS ems_esp_unique ON ems_esp (time, topic);

-- Recreating this CAGG loses buckets older than the ems_esp retention window — they live only here.
CREATE MATERIALIZED VIEW ems_esp_boiler_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket,
       avg(curflowtemp) AS curflowtemp_avg, max(curflowtemp) AS curflowtemp_max,
       avg(rettemp)     AS rettemp_avg,
       avg(outdoortemp) AS outdoortemp_avg,
       avg(syspress)    AS syspress_avg,
       avg(curburnpow)  AS curburnpow_avg,
       sum(heatingactive) AS heatingactive_samples,
       -- Fault code (EMS-ESP UINT16), 0 = no fault; max = worst code in the bucket.
       max(servicecodenumber) AS servicecodenumber_max,
       count(*)         AS sample_count
FROM ems_esp WHERE topic = 'boiler_data'
GROUP BY bucket WITH NO DATA;

CREATE MATERIALIZED VIEW ems_esp_dhw_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket,
       avg(curtemp)  AS curtemp_avg,
       avg(curflow)  AS curflow_avg,
       avg(settemp)  AS settemp_avg,
       sum(charging) AS charging_samples,
       count(*)      AS sample_count
FROM ems_esp WHERE topic = 'boiler_data_dhw'
GROUP BY bucket WITH NO DATA;

-- =========================================================
-- WARP — split along the WARP-API topic hierarchy.
-- =========================================================

-- warp.rtc.time, warp.esp32.temperature, warp.ntp.state
CREATE TABLE warp_system (
    time       TIMESTAMPTZ NOT NULL,
    sub_topic  TEXT        NOT NULL
);
SELECT create_hypertable('warp_system', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON warp_system (sub_topic, time DESC);
CREATE UNIQUE INDEX IF NOT EXISTS warp_system_unique ON warp_system (time, sub_topic);

-- warp.evse.state, warp.evse.low_level_state
-- Typed: 4 state/error fields used in energy-wallbox dashboard.
CREATE TABLE warp_evse (
    time                     TIMESTAMPTZ NOT NULL,
    sub_topic                TEXT        NOT NULL,
    charger_state            SMALLINT,
    error_state              SMALLINT,
    contactor_error          SMALLINT,
    dc_fault_current_state   SMALLINT,
    allowed_charging_current DOUBLE PRECISION,
    iec61851_state           SMALLINT,
    lock_state               SMALLINT,
    contactor_state          SMALLINT
);
SELECT create_hypertable('warp_evse', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON warp_evse (sub_topic, time DESC);
CREATE UNIQUE INDEX IF NOT EXISTS warp_evse_unique ON warp_evse (time, sub_topic);

-- warp.charge_manager.{state, low_level_state, config, available_current, ...}
CREATE TABLE warp_charge_manager (
    time       TIMESTAMPTZ NOT NULL,
    sub_topic  TEXT        NOT NULL
);
SELECT create_hypertable('warp_charge_manager', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON warp_charge_manager (sub_topic, time DESC);
CREATE UNIQUE INDEX IF NOT EXISTS warp_charge_manager_unique ON warp_charge_manager (time, sub_topic);

-- warp.charge_tracker.{state, current_charge, last_charges}
-- Typed: 4 fields from energy-wallbox dashboard.
CREATE TABLE warp_charge_tracker (
    time                   TIMESTAMPTZ      NOT NULL,
    sub_topic              TEXT             NOT NULL,
    user_id                TEXT,
    charge_duration        DOUBLE PRECISION,   -- minutes
    energy_charged         DOUBLE PRECISION,   -- kWh
    tracked_charges        INTEGER,
    authorization_type     DOUBLE PRECISION,
    meter_start            DOUBLE PRECISION,
    timestamp_minutes      DOUBLE PRECISION,
    evse_uptime_start      DOUBLE PRECISION,
    first_charge_timestamp DOUBLE PRECISION,
    generator_state        SMALLINT
);
SELECT create_hypertable('warp_charge_tracker', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON warp_charge_tracker (sub_topic, time DESC);
CREATE INDEX ON warp_charge_tracker (user_id, time DESC) WHERE user_id IS NOT NULL;
-- WARP republishes warp.charge_tracker.last_charges periodically with the same
-- historical charges. After the array-unarchive in redpanda-connect, the stream
-- uses to_timestamp(timestamp_minutes * 60) as the row's `time`, so
-- (time, timestamp_minutes) uniquely identifies a completed charge — the
-- partial unique index lets INSERT ... ON CONFLICT DO NOTHING drop repeats.
CREATE UNIQUE INDEX IF NOT EXISTS warp_charge_tracker_last_charges_unique
    ON warp_charge_tracker (time, timestamp_minutes)
    WHERE sub_topic = 'charge_tracker.last_charges';

-- warp.meter.all_values (86 floats), warp.meters.<N>.values (39 floats), warp.meters.<N>.update
-- Typed: phase V/A/W (positions 0-8 confirmed via Telegraf XPath).
CREATE TABLE warp_meter (
    time        TIMESTAMPTZ      NOT NULL,
    sub_topic   TEXT             NOT NULL,
    meter_id    SMALLINT,                        -- 0, 1, ... from `warp.meters.<N>.values`; NULL for `warp.meter.all_values`
    voltage_l1  DOUBLE PRECISION,
    voltage_l2  DOUBLE PRECISION,
    voltage_l3  DOUBLE PRECISION,
    current_l1  DOUBLE PRECISION,
    current_l2  DOUBLE PRECISION,
    current_l3  DOUBLE PRECISION,
    power_l1    DOUBLE PRECISION,
    power_l2    DOUBLE PRECISION,
    power_l3    DOUBLE PRECISION
);
SELECT create_hypertable('warp_meter', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON warp_meter (sub_topic, time DESC);
CREATE INDEX ON warp_meter (meter_id, time DESC) WHERE meter_id IS NOT NULL;
-- NULLS NOT DISTINCT so warp.meter.all_values rows (meter_id IS NULL) still dedupe.
CREATE UNIQUE INDEX IF NOT EXISTS warp_meter_unique
    ON warp_meter (time, sub_topic, meter_id) NULLS NOT DISTINCT;

CREATE MATERIALIZED VIEW warp_meter_1h
WITH (timescaledb.continuous, timescaledb.materialized_only = true) AS
SELECT time_bucket('1 hour', time) AS bucket, meter_id,
       avg(power_l1 + power_l2 + power_l3) AS power_total_avg,
       max(power_l1 + power_l2 + power_l3) AS power_total_max,
       avg(voltage_l1) AS voltage_l1_avg,
       avg(voltage_l2) AS voltage_l2_avg,
       avg(voltage_l3) AS voltage_l3_avg,
       avg(current_l1) AS current_l1_avg,
       avg(current_l2) AS current_l2_avg,
       avg(current_l3) AS current_l3_avg,
       count(*) AS sample_count
FROM warp_meter WHERE meter_id IS NOT NULL
GROUP BY bucket, meter_id WITH NO DATA;

-- =========================================================
-- UniFi Protect Alarm Manager events
-- (node-RED HTTP webhook /unifi-protect enriches each trigger in
--  payload.alarm.triggers[] with alarm-level context, splits, and
--  publishes one NATS message per trigger to
--  unifi.events.<camera>.<detection_type>, where <camera> is the
--  human-readable name resolved from the device MAC.)
-- Typed columns for fields used in queries; everything else lives in raw.
-- Only own property recorded → no retention policy.
-- =========================================================
CREATE TABLE IF NOT EXISTS unifi_events (
    time            TIMESTAMPTZ NOT NULL,
    camera          TEXT        NOT NULL,    -- resolved name (fassade, eingang, terrasse_wohnzimmer, terrasse_esszimmer)
    detection_type  TEXT        NOT NULL,    -- trigger.key: person, motion, line_crossed, face_known, vehicle, license_plate_*, audio_alarm_*, admin_geolocation
    score           SMALLINT,                -- sourceEvent.score 0..100 (0 for plain motion)
    event_type      TEXT,                    -- sourceEvent.type: motion, smartDetectZone, smartDetectLine, ...
    value           TEXT,                    -- face name / license plate / geofence phrase; NULL for plain person/motion
    event_id        TEXT,                    -- trigger.eventId (UUID, also sourceEvent.id)
    event_link      TEXT,                    -- alarm.eventLocalLink (enriched onto trigger in node-RED before split)
    raw             JSONB
);
SELECT create_hypertable('unifi_events', 'time', chunk_time_interval => INTERVAL '7 days');
CREATE INDEX ON unifi_events (camera, time DESC);
CREATE INDEX ON unifi_events (detection_type, time DESC);
CREATE INDEX ON unifi_events (event_id, time DESC) WHERE event_id IS NOT NULL;
-- One UniFi alarm.eventId fans out to multiple triggers (e.g. line_crossed +
-- person on the same camera), so the unique key includes detection_type.
-- Partial index because event_id is nullable for legacy / smoke-test rows.
CREATE UNIQUE INDEX IF NOT EXISTS unifi_events_unique
    ON unifi_events (time, event_id, camera, detection_type)
    WHERE event_id IS NOT NULL;

-- =========================================================
-- Dyson Luftreiniger (dyson-nats-bridge → dyson.<device>.environment)
-- Own bridge, schema is under our control. Entry-level PC1 carries only
-- the particulate sensor; sleeping sensors omit their field → NULL.
-- =========================================================
CREATE TABLE dyson_environment (
    time    TIMESTAMPTZ NOT NULL,
    device  TEXT        NOT NULL,
    pm25    SMALLINT,
    pm10    SMALLINT,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('dyson_environment', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON dyson_environment (device, time DESC);

-- =========================================================
-- Dyson Luftreiniger control state (dyson-nats-bridge → dyson.<device>.state)
-- `power` is the commanded state, `fan_running` whether the fan actually
-- turns — they differ in auto mode. `speed` 0 encodes auto; oscillation_mode
-- 0=off, 1..4 = 45/90/180/350 degrees. `locked` is a bridge-side flag with no
-- counterpart on the device. Fields the model does not report stay NULL.
-- =========================================================
CREATE TABLE dyson_state (
    time             TIMESTAMPTZ NOT NULL,
    device           TEXT        NOT NULL,
    power            BOOLEAN,
    auto             BOOLEAN,
    speed            SMALLINT,
    oscillation      BOOLEAN,
    oscillation_mode SMALLINT,
    night            BOOLEAN,
    fan_running      BOOLEAN,
    filter_life      SMALLINT,
    locked           BOOLEAN,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('dyson_state', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON dyson_state (device, time DESC);

-- =========================================================
-- Comfee/Midea Entfeuchter (midea-nats-bridge → midea.<device>.environment)
-- =========================================================
CREATE TABLE midea_environment (
    time          TIMESTAMPTZ NOT NULL,
    device        TEXT        NOT NULL,
    humidity      SMALLINT,
    temperature_c REAL,
    tank_level    SMALLINT,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('midea_environment', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON midea_environment (device, time DESC);

-- =========================================================
-- Comfee/Midea Entfeuchter control state (→ midea.<device>.state)
-- `mode` and `fan_speed` are the appliance's own integers, deliberately
-- untranslated — the library's 0-15 / 0-127 are library bounds, not device
-- capabilities. ion/pump/filter_indicator stay NULL on models that do not
-- advertise the capability; the bridge omits them rather than reporting false.
-- =========================================================
CREATE TABLE midea_state (
    time             TIMESTAMPTZ NOT NULL,
    device           TEXT        NOT NULL,
    power            BOOLEAN,
    mode             SMALLINT,
    fan_speed        SMALLINT,
    target_humidity  SMALLINT,
    tank_full        BOOLEAN,
    sleep            BOOLEAN,
    defrosting       BOOLEAN,
    ion              BOOLEAN,
    pump             BOOLEAN,
    filter_indicator BOOLEAN,
    error_code       SMALLINT,
    locked           BOOLEAN,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('midea_state', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON midea_state (device, time DESC);

-- =========================================================
-- Miele kitchen appliances (miele-nats-bridge → miele.<device>.state)
-- The bridge omits fields an appliance does not report, so a row is a partial
-- snapshot and untouched columns stay NULL. `program`/`phase` are the codes
-- compacted into DPT 5.010 for the bus; `program_id`/`phase_id` keep Miele's
-- raw ids, which the selectable-program list and the runtime state number
-- differently. `*_name` is NULL wherever the API supplies no plain-text name.
-- =========================================================
CREATE TABLE miele_state (
    time                      TIMESTAMPTZ NOT NULL,
    device                    TEXT        NOT NULL,
    status                    SMALLINT,
    status_name               TEXT,
    program_id                INTEGER,
    program                   SMALLINT,
    program_name              TEXT,
    phase_id                  INTEGER,
    phase                     SMALLINT,
    phase_name                TEXT,
    remaining_minutes         INTEGER,
    start_minutes             INTEGER,
    elapsed_minutes           INTEGER,
    temperature_c             REAL,
    target_temperature_c      REAL,
    core_temperature_c        REAL,
    core_target_temperature_c REAL,
    failure                   BOOLEAN,
    info                      BOOLEAN,
    door_open                 BOOLEAN,
    remote_control            BOOLEAN,
    mobile_start              BOOLEAN,
    light                     BOOLEAN,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('miele_state', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON miele_state (device, time DESC);

-- =========================================================
-- Miele ecoFeedback per programme run (→ miele.<device>.eco)
-- Only present while a programme runs or has just finished. The consumption
-- counters are cumulative within a run; the forecasts are Miele's own 0..1
-- relative estimate rather than an absolute prediction.
-- =========================================================
CREATE TABLE miele_eco (
    time            TIMESTAMPTZ NOT NULL,
    device          TEXT        NOT NULL,
    energy_kwh      REAL,
    energy_unit     TEXT,
    water_l         REAL,
    water_unit      TEXT,
    energy_forecast REAL,
    water_forecast  REAL,
    PRIMARY KEY (time, device)
);
SELECT create_hypertable('miele_eco', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON miele_eco (device, time DESC);

-- =========================================================
-- RuuviTag readings via the ESPHome receiver (→ ruuvi.<floor>.<room>.<quantity>)
-- Long form, because ESPHome publishes each quantity as its own message: one
-- 60 s average per row. `room` is the house's room key as in faults.yaml
-- (`OG.Badezimmer-Kinder`); it is set per tag in the firmware, so a tag moved
-- to another room is renamed there. Quantities and units: temperature °C,
-- humidity %, pressure hPa, battery_voltage V, movement_counter (wraps at
-- 255), rssi dBm.
-- =========================================================
CREATE TABLE ruuvi (
    time     TIMESTAMPTZ      NOT NULL,
    room     TEXT             NOT NULL,
    quantity TEXT             NOT NULL,
    value    DOUBLE PRECISION NOT NULL,
    PRIMARY KEY (time, room, quantity)
);
SELECT create_hypertable('ruuvi', 'time', chunk_time_interval => INTERVAL '1 day');
CREATE INDEX ON ruuvi (room, quantity, time DESC);

-- =========================================================
-- Continuous Aggregate Refresh Policies
-- =========================================================
SELECT add_continuous_aggregate_policy('knx_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('knx_appliance_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('knx_text_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('solaredge_inverter_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('solaredge_powerflow_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('solaredge_battery_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('solaredge_module_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('ems_esp_boiler_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('ems_esp_dhw_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');
SELECT add_continuous_aggregate_policy('warp_meter_1h',
    start_offset => INTERVAL '2 days', end_offset => INTERVAL '1 hour',
    schedule_interval => INTERVAL '1 hour');

-- knx_1h repeats `ga` and `knx_name` once per channel *per hour* — 2600
-- addresses times 8760 buckets a year — which made the aggregate larger than
-- the compressed raw table it summarises. Segmenting by `ga` stores both once
-- per segment instead: a chunk drops from 11 MB to 32 kB. compress_after is
-- 7 days, well clear of the 2-day refresh window, so the policy never touches
-- a chunk the refresh still rewrites. The other aggregates are a few MB each
-- and not worth the same treatment.
ALTER MATERIALIZED VIEW knx_1h SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'ga',
    timescaledb.compress_orderby = 'bucket DESC');
SELECT add_compression_policy('knx_1h', INTERVAL '7 days');

-- =========================================================
-- Native compression — segment_by chosen for the column the queries
-- usually filter on; order_by time DESC matches "most recent first".
-- compress_after = 2 days aligns with the CAGG refresh window
-- (start_offset => 2 days) so the materialization always reads from
-- heap, while still leaving today + yesterday in the live-write window
-- for cheap point lookups and late-arriving rows.
-- =========================================================
ALTER TABLE knx SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'ga',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE knx_text SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'ga',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE solaredge_inverter SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'inverter_id',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE solaredge_powerflow SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'inverter_id',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE solaredge_battery SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'inverter_id',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE solaredge_module SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'serial',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE ems_esp SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'topic',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE warp_system SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'sub_topic',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE warp_evse SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'sub_topic',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE warp_charge_manager SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'sub_topic',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE warp_charge_tracker SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'sub_topic',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE warp_meter SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'meter_id',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE dyson_environment SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE dyson_state SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE midea_environment SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE midea_state SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE miele_state SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE miele_eco SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'device',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE ruuvi SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'room, quantity',
    timescaledb.compress_orderby = 'time DESC');
ALTER TABLE unifi_events SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'camera',
    timescaledb.compress_orderby = 'time DESC');

SELECT add_compression_policy('knx',                 INTERVAL '2 days');
SELECT add_compression_policy('knx_text',            INTERVAL '2 days');
SELECT add_compression_policy('solaredge_inverter',  INTERVAL '2 days');
SELECT add_compression_policy('solaredge_powerflow', INTERVAL '2 days');
SELECT add_compression_policy('solaredge_battery',   INTERVAL '2 days');
SELECT add_compression_policy('solaredge_module',    INTERVAL '2 days');
SELECT add_compression_policy('ems_esp',             INTERVAL '2 days');
SELECT add_compression_policy('warp_system',         INTERVAL '2 days');
SELECT add_compression_policy('warp_evse',           INTERVAL '2 days');
SELECT add_compression_policy('warp_charge_manager', INTERVAL '2 days');
SELECT add_compression_policy('warp_charge_tracker', INTERVAL '2 days');
SELECT add_compression_policy('warp_meter',          INTERVAL '2 days');
SELECT add_compression_policy('dyson_environment',   INTERVAL '2 days');
SELECT add_compression_policy('dyson_state',         INTERVAL '2 days');
SELECT add_compression_policy('midea_environment',   INTERVAL '2 days');
SELECT add_compression_policy('midea_state',         INTERVAL '2 days');
SELECT add_compression_policy('miele_state',         INTERVAL '2 days');
SELECT add_compression_policy('miele_eco',           INTERVAL '2 days');
SELECT add_compression_policy('ruuvi',               INTERVAL '2 days');
SELECT add_compression_policy('unifi_events',        INTERVAL '7 days');

-- =========================================================
-- Retention policies — 365d on every hot hypertable. Raw chunks past
-- this age are dropped; CAGGs continue to serve aggregated history
-- because of materialized_only = true (set inline above).
-- =========================================================
SELECT add_retention_policy('knx',                 INTERVAL '365 days');
SELECT add_retention_policy('knx_text',            INTERVAL '365 days');
SELECT add_retention_policy('solaredge_inverter',  INTERVAL '365 days');
SELECT add_retention_policy('solaredge_powerflow', INTERVAL '365 days');
SELECT add_retention_policy('solaredge_battery',   INTERVAL '365 days');
SELECT add_retention_policy('solaredge_module',    INTERVAL '365 days');
SELECT add_retention_policy('ems_esp',             INTERVAL '365 days');
SELECT add_retention_policy('warp_system',         INTERVAL '365 days');
SELECT add_retention_policy('warp_evse',           INTERVAL '365 days');
SELECT add_retention_policy('warp_charge_manager', INTERVAL '365 days');
SELECT add_retention_policy('warp_charge_tracker', INTERVAL '365 days');
SELECT add_retention_policy('warp_meter',          INTERVAL '365 days');
SELECT add_retention_policy('dyson_environment',   INTERVAL '365 days');
SELECT add_retention_policy('dyson_state',         INTERVAL '365 days');
SELECT add_retention_policy('midea_environment',   INTERVAL '365 days');
SELECT add_retention_policy('midea_state',         INTERVAL '365 days');
SELECT add_retention_policy('miele_state',         INTERVAL '365 days');
SELECT add_retention_policy('miele_eco',           INTERVAL '365 days');
SELECT add_retention_policy('ruuvi',               INTERVAL '365 days');

-- =========================================================
-- GA catalog — GA → name/room/function/description lookup,
-- populated by the knx-nats-bridge import-ga-catalog Job from
-- its ConfigMap. `space_path` is the ETS building tree from the top
-- down to the GA's space (last element = room), so a consumer
-- collects every GA beneath a floor or building part by prefix.
-- `writable` is the catalog's flag: a device acts on writes to the GA.
-- The `ga_catalog_view` view
-- joins `knx` against the catalog so MCP tools can filter / group by
-- room or function in plain SQL.
-- =========================================================
CREATE TABLE IF NOT EXISTS ga_catalog (
    ga          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    room        TEXT,
    function    TEXT,
    description TEXT,
    dpt         TEXT NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Last, as on the live cluster, where they were added by ALTER TABLE.
    space_path  TEXT[],
    writable    BOOLEAN NOT NULL DEFAULT false
);
CREATE INDEX IF NOT EXISTS ga_catalog_room_idx     ON ga_catalog (room) WHERE room IS NOT NULL;
CREATE INDEX IF NOT EXISTS ga_catalog_function_idx ON ga_catalog (function);

CREATE OR REPLACE VIEW ga_catalog_view AS
SELECT k.time, k.ga, k.knx_main, k.knx_middle, k.knx_sub, k.dpt, k.value,
       n.name AS ga_name, n.room, n.function, n.description
FROM knx k LEFT JOIN ga_catalog n USING (ga);

-- =========================================================
-- forecast — what the diagnostics engine's forecast pulls predict:
-- Forecast.Solar's power curve and Open-Meteo's weather hours. The engine
-- publishes each pull on forecast.*.series and the forecast pipeline
-- stores one row per instant and metric; a later pull overwrites it, and
-- created_at is the time of the pull that wrote the row.
-- Written by connect, read by the read-only roles.
-- =========================================================
CREATE TABLE IF NOT EXISTS forecast (
    forecast_for    TIMESTAMPTZ      NOT NULL,
    created_at      TIMESTAMPTZ      NOT NULL DEFAULT now(),
    source          TEXT             NOT NULL,
    metric          TEXT             NOT NULL,
    model           TEXT             NOT NULL,
    forecast_value  DOUBLE PRECISION,
    forecast_lower  DOUBLE PRECISION,
    forecast_upper  DOUBLE PRECISION,
    PRIMARY KEY (forecast_for, source, metric, model)
);
SELECT create_hypertable('forecast', 'forecast_for', chunk_time_interval => INTERVAL '7 days');
CREATE INDEX ON forecast (model, forecast_for DESC);
SELECT add_retention_policy('forecast', INTERVAL '90 days');

-- =========================================================
-- satellite_radiation — what the sky delivered over the site: the global
-- horizontal, direct normal and diffuse horizontal irradiance EUMETSAT
-- SARAH-3 derives from orbit, pulled hourly through Open-Meteo by the
-- engine's satellite-radiation job, published on pv.satellite_radiation
-- and stored by the pipeline of that name. One row per hour and model; a value
-- at T is the backward mean over (T-1h, T] in W/m². What a plane makes of
-- an hour is computed by the engine from the site file, never stored. An
-- hour the satellite has not delivered has no row — a day with fewer than
-- 24 rows is unjudged, never zero.
-- Written by connect, read by the read-only roles.
-- =========================================================
CREATE TABLE IF NOT EXISTS satellite_radiation (
    time       TIMESTAMPTZ      NOT NULL,
    model      TEXT             NOT NULL,
    ghi_w_m2   DOUBLE PRECISION NOT NULL,
    dni_w_m2   DOUBLE PRECISION NOT NULL,
    dhi_w_m2   DOUBLE PRECISION NOT NULL,
    created_at TIMESTAMPTZ      NOT NULL DEFAULT now(),
    PRIMARY KEY (time, model)
);
SELECT create_hypertable('satellite_radiation', 'time', chunk_time_interval => INTERVAL '30 days');
-- Public and re-fetchable, so bounded: three years = the calibration year plus two judged years.
SELECT add_retention_policy('satellite_radiation', INTERVAL '3 years');

-- =========================================================
-- Declared copies — what the site file and the fault list declare, copied
-- into the database so a panel can join on it. The engine rewrites both at
-- the start of every detect-faults run and deletes what is no longer
-- declared; the files in Git stay the truth, never these rows.
-- `pv_planes` is one row per plane of the site, under the plane's key
-- and with the name its addresses carry (`catalog_name`).
-- `fault_references` is one row per declared reference of a fault:
-- `subject` is the reference's key (a device, a plane), `name` its
-- innermost field (`healthy_ma`, or `jan` … a plane's `performance_ratio`).
-- Written by lares_diagnostics_engine_rw, read by the read-only roles.
-- =========================================================
CREATE TABLE IF NOT EXISTS pv_planes (
    plane           TEXT             PRIMARY KEY,
    inverter_id     INTEGER          NOT NULL,
    inverter_serial TEXT,
    tilt            DOUBLE PRECISION NOT NULL,
    azimuth         DOUBLE PRECISION NOT NULL,
    kwp             DOUBLE PRECISION NOT NULL,
    updated_at      TIMESTAMPTZ      NOT NULL DEFAULT now(),
    -- Last, as on the live cluster, where it was added by ALTER TABLE.
    catalog_name    TEXT
);

CREATE TABLE IF NOT EXISTS fault_references (
    fault      TEXT             NOT NULL,
    subject    TEXT             NOT NULL,
    name       TEXT             NOT NULL,
    value      DOUBLE PRECISION NOT NULL,
    updated_at TIMESTAMPTZ      NOT NULL DEFAULT now(),
    PRIMARY KEY (fault, subject, name)
);

-- =========================================================
-- pv_expected_yield — what each plane should have made per UTC day, as the
-- engine computes it from the satellite's sky, the site file and the
-- plane's performance ratio. A panel cannot rebuild the number (sun
-- position, reflection, horizon, inverter limit), so it reads it here.
-- Every run of the fault that judges the planes recomputes the whole
-- stored series and publishes it on pv.expected_yield; the pipeline of
-- this table's name makes the table equal to the message: the rows follow
-- the files as they are now, and a day the satellite series holds
-- incompletely has no row. `updated_at` moves only with the value, to
-- the time the run computed it.
-- Written by connect, read by the read-only roles.
-- =========================================================
CREATE TABLE IF NOT EXISTS pv_expected_yield (
    plane        TEXT             NOT NULL,
    day          DATE             NOT NULL,
    expected_kwh DOUBLE PRECISION NOT NULL,
    updated_at   TIMESTAMPTZ      NOT NULL DEFAULT now(),
    PRIMARY KEY (plane, day)
);

-- =========================================================
-- Episodes — repeated observations of one fault fold into one episode,
-- the unit that reports, notifications and verdicts address. Per-bucket
-- observations stay underneath as evidence, each with its severity — the
-- episode's trajectory; the events table's key caps notifications at one
-- appear/escalate/end per episode. `folded` marks episodes imported once
-- at cutover rather than observed live; `externally_delivered` marks
-- episodes whose fault Basalte detected and delivered itself — the engine
-- only records them, nothing downstream notifies a second time.
-- `fingerprint` is the rule that last made the row — the fault's kind and
-- parameters — so a later rule can tell its own rows from an earlier
-- rule's leftovers; NULL on rows older than the stamp.
-- `subject` is the engine's own token for what was measured: a group
-- address for a channel fault, a slug for one measured on a room or a
-- plant. `entity_kind` says which, and `entity_ref` is the group address
-- the catalog resolves — the subject itself for a channel, a channel that
-- stands for the room or plant otherwise. A ref is never the channel a
-- room fault measured: it compares a setpoint against a reading, so
-- reporting either as "the channel" would be a claim the fault never made.
-- Both NULL on rows older than the columns; `episode_view` reads those the
-- way they were always read.
-- `trace_id` is the trace of the run that last opened, escalated or ended
-- the row; NULL when that run was not traced. `traced_at` is when that run
-- ran, in wall time: the row's other times are the frontier's, and how long
-- Tempo and Loki keep the run counts from here.
-- Written by lares_diagnostics_engine_rw, read by lares_mcp_bridge_ro / grafana_ro.
-- Plain tables, no hypertable — episode volume is a handful a week.
-- =========================================================
CREATE TABLE IF NOT EXISTS episodes (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    fault        TEXT             NOT NULL,
    subject      TEXT             NOT NULL,
    entity_kind  TEXT             CHECK (entity_kind IN ('channel', 'room', 'plant')),
    entity_ref   TEXT,
    started_at   TIMESTAMPTZ      NOT NULL,
    last_seen_at TIMESTAMPTZ      NOT NULL,
    -- Set when the quiet window makes the end decidable, not at last_seen_at.
    ended_at     TIMESTAMPTZ,
    severity     SMALLINT         NOT NULL CHECK (severity BETWEEN 1 AND 3),
    peak_score   DOUBLE PRECISION NOT NULL,
    folded       BOOLEAN          NOT NULL DEFAULT false,
    externally_delivered BOOLEAN  NOT NULL DEFAULT false,
    fingerprint  TEXT,
    created_at   TIMESTAMPTZ      NOT NULL DEFAULT now(),
    -- Last, as on the live cluster, where they were added by ALTER TABLE.
    trace_id     TEXT,
    traced_at    TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS episodes_fault_started_at_idx ON episodes (fault, started_at DESC);
-- One open episode per fault and subject, enforced for every writer.
CREATE UNIQUE INDEX IF NOT EXISTS episodes_open_idx
    ON episodes (fault, subject) WHERE ended_at IS NULL;

CREATE TABLE IF NOT EXISTS episode_observations (
    episode_id BIGINT           NOT NULL REFERENCES episodes (id),
    time       TIMESTAMPTZ      NOT NULL,
    score      DOUBLE PRECISION NOT NULL,
    severity   SMALLINT         NOT NULL CHECK (severity BETWEEN 1 AND 3),
    value      DOUBLE PRECISION,
    PRIMARY KEY (episode_id, time)
);

CREATE TABLE IF NOT EXISTS episode_events (
    episode_id BIGINT      NOT NULL REFERENCES episodes (id),
    kind       TEXT        NOT NULL CHECK (kind IN ('appeared', 'escalated', 'ended')),
    time       TIMESTAMPTZ NOT NULL,
    severity   SMALLINT    NOT NULL CHECK (severity BETWEEN 0 AND 3),
    PRIMARY KEY (episode_id, kind)
);

-- =========================================================
-- Fault read cursors — how far an external fault has read the bus
-- archive. Basalte writes those faults' severities to the bus itself; the
-- engine reads the writes back and records episodes, and this row is where
-- it stops reading: the next run continues from `read_through`, a fault
-- switched on starts the record at its first run instead of folding
-- thirty days of test and rebuild telegrams into phantom episodes.
-- One row per fault; a fault that never ran has none.
-- Written by lares_diagnostics_engine_rw, read by the same engine's read role.
-- =========================================================
CREATE TABLE IF NOT EXISTS fault_cursors (
    fault        TEXT        PRIMARY KEY,
    read_through TIMESTAMPTZ NOT NULL,
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =========================================================
-- Episode verdicts — was that situation real, or was it nonsense? One row
-- per episode: the primary key is what makes a second thought overwrite the
-- first instead of stacking beside it. Binary on purpose, and attached to
-- the individual episode rather than the fault, so it stays visible *when*
-- a fault is wrong — only at night, only in summer, only while the laundry
-- runs. Nothing in the detection pipeline reads this table; the counts are
-- shown per fault on the dashboard and thresholds stay a human decision.
-- Written by lares_mcp_bridge_verdict — a role that may touch this table and
-- nothing else, because the MCP bridge is where verdicts are given.
-- Read by lares_mcp_bridge_ro / grafana_ro.
-- =========================================================
CREATE TABLE IF NOT EXISTS episode_verdicts (
    episode_id BIGINT      PRIMARY KEY REFERENCES episodes (id),
    verdict    TEXT        NOT NULL CHECK (verdict IN ('real', 'nonsense')),
    decided_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =========================================================
-- One reading of an episode, so the dashboard, the MCP bridge and anything
-- else resolve a subject the same way instead of each carrying its own copy
-- of the rule. `affected` is what a person recognises: the channel's name
-- for a channel fault, the room for a room fault, the plant's own token for
-- a plant — never a channel for a fault that did not measure one. A PV
-- module, whose subject is its serial, reads as the name the portal gave
-- it last and the house's word for its plane.
-- Rows written before `entity_kind` existed carry neither column; they are
-- read as they always were, by pulling a group address out of the subject.
-- =========================================================
CREATE OR REPLACE VIEW episode_view AS
WITH resolved AS (
    SELECT e.*,
           COALESCE(
               e.entity_kind,
               CASE WHEN e.subject ~ '[0-9]+/[0-9]+/[0-9]+' THEN 'channel' END
           ) AS kind,
           COALESCE(
               e.entity_ref, substring(e.subject from '[0-9]+/[0-9]+/[0-9]+')
           ) AS ref
    FROM episodes e
)
SELECT r.id, r.fault, r.subject, r.kind AS entity_kind, r.ref AS entity_ref,
       -- Only a channel fault was measured on the channel the ref names;
       -- for the others the ref merely locates the room.
       CASE WHEN r.kind = 'channel' THEN c.ga END   AS channel_ga,
       CASE WHEN r.kind = 'channel' THEN c.name END AS channel_name,
       c.room,
       -- A module's serial reads as its portal name and plane. Anything
       -- the catalog does not know falls back the way it always did: the
       -- bracketed label, then the subject itself.
       COALESCE(
           CASE r.kind WHEN 'channel' THEN c.name WHEN 'room' THEN c.room END,
           m.name || COALESCE(' (' || m.plane || ')', ''),
           substring(r.subject from '\[([^]]+)\]'),
           r.subject
       ) AS affected,
       r.severity, r.started_at, r.last_seen_at, r.ended_at,
       r.peak_score, r.folded, r.externally_delivered, r.fingerprint,
       v.verdict, v.decided_at,
       -- Last, as on the live cluster, where the view was replaced in place.
       r.trace_id, r.traced_at
FROM resolved r
LEFT JOIN ga_catalog c ON c.ga = r.ref
-- A subject that is a module's serial: the newest row the portal sent for
-- it, and the house's word for the plane its inverter feeds.
LEFT JOIN LATERAL (
    SELECT s.name, p.catalog_name AS plane
    FROM solaredge_module s
    LEFT JOIN pv_planes p ON p.inverter_serial = s.inverter_serial
    WHERE r.kind IS NULL AND s.serial = r.subject
    ORDER BY s.time DESC
    LIMIT 1
) m ON true
LEFT JOIN episode_verdicts v ON v.episode_id = r.id;

-- =========================================================
-- Ledger — one row per run of every use case, whatever started it: an
-- episode event, a schedule, a chat message or a hand. The row is written
-- before the run starts, so the unique key doubles as the trigger's dedupe
-- key: a second event on the same subject conflicts instead of starting a
-- second run. `subject_key` stays NULL for runs without a subject, which
-- is why those never collide. `output_ref` and `output_state` share their
-- positions — one entry per delivered output, the state filled only where
-- the target has one (a pull request is open, merged or closed; a Discord
-- message has no state). `tool_trace` records which tools a run called,
-- never what they returned. `verdict` is the person's judgement on the
-- output, written by the MCP bridge and nothing else. `enduser_id` is the
-- handle of the person a chat turn answered, named as OpenTelemetry's
-- `enduser.id`, and
-- `surface` is `discord` or `web`, where the turn came in; a machine's
-- run leaves both NULL. `trace_id` is set only when the run's trace was
-- sampled.
-- Written by lares_agent_trigger, read by the read-only roles.
-- Plain table, no hypertable — run volume is a handful a day.
-- =========================================================
CREATE TABLE IF NOT EXISTS agent_runs (
    id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    use_case          TEXT           NOT NULL,
    trigger           TEXT           NOT NULL CHECK (trigger IN ('event', 'schedule', 'message', 'manual')),
    subject_kind      TEXT           NOT NULL CHECK (subject_kind IN ('episode', 'alert_group', 'chat', 'none')),
    subject_key       TEXT,
    session_id        TEXT,
    enduser_id        TEXT,
    surface           TEXT           CHECK (surface IN ('discord', 'web')),
    harness_run_id    TEXT,
    trace_id          TEXT,
    status            TEXT           NOT NULL CHECK (status IN ('queued', 'running', 'completed', 'failed', 'capped')),
    attempt           SMALLINT       NOT NULL DEFAULT 1,
    error             TEXT,
    tldr              TEXT,
    text              TEXT,
    language          TEXT,
    output_ref        TEXT[]         NOT NULL DEFAULT '{}',
    output_state      TEXT[]         NOT NULL DEFAULT '{}',
    model_source      TEXT,
    model             TEXT,
    tokens_in         INTEGER,
    tokens_out        INTEGER,
    cost              NUMERIC(10, 6),
    duration          INTERVAL,
    tool_trace        JSONB,
    verdict           TEXT           CHECK (verdict IN ('helpful', 'useless')),
    verdict_at        TIMESTAMPTZ,
    created_at        TIMESTAMPTZ    NOT NULL DEFAULT now(),
    finished_at       TIMESTAMPTZ,
    -- One state per delivered output, positions matching.
    CONSTRAINT agent_runs_output_positions
        CHECK (cardinality(output_ref) = cardinality(output_state)),
    -- array_remove first, because containment does not hold for the NULL
    -- entries that stand for outputs without a state.
    CONSTRAINT agent_runs_output_state_values
        CHECK (array_remove(output_state, NULL) <@ ARRAY['open', 'merged', 'closed'])
);
-- The trigger's dedupe key: insert first, a conflict is a skip.
CREATE UNIQUE INDEX IF NOT EXISTS agent_runs_subject_idx
    ON agent_runs (use_case, subject_kind, subject_key);
CREATE INDEX IF NOT EXISTS agent_runs_use_case_created_at_idx
    ON agent_runs (use_case, created_at DESC);
CREATE INDEX IF NOT EXISTS agent_runs_enduser_id_created_at_idx
    ON agent_runs (enduser_id, created_at DESC);

-- =========================================================
-- An episode's newest explanation, so the dashboard and the MCP bridge
-- pick the same one instead of each carrying its own copy of the rule:
-- the newest completed run on the episode that left a first line. A run
-- still going, capped or failed has nothing to show beside it. The subject
-- key is the episode id, alone or with the event kind behind a colon.
-- =========================================================
CREATE OR REPLACE VIEW episode_explanation_view AS
SELECT DISTINCT ON (episode_id)
       -- Inside CASE, so a filter pushed into the view never casts a chat key.
       CASE WHEN r.subject_kind = 'episode'
            THEN split_part(r.subject_key, ':', 1)::bigint
       END AS episode_id,
       r.id AS run_id, r.tldr, r.text, r.created_at
FROM agent_runs r
WHERE r.subject_kind = 'episode'
  AND r.status = 'completed'
  AND r.tldr IS NOT NULL
ORDER BY episode_id, r.created_at DESC;

-- =========================================================
-- Memory — the working notes of one use case, bounded to about 8 KB by
-- the writer so the notes stay readable on the dashboard and never grow
-- into a hidden second truth beside the ledger. Owner-editable.
-- =========================================================
CREATE TABLE IF NOT EXISTS agent_memory (
    use_case   TEXT        PRIMARY KEY,
    text       TEXT        NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
