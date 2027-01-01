# Changelog

## metrosp 2.2.0

- Added `line_infrastructure_monthly`, with 38 observed months of
  METRO-operated line station counts and lengths from October 2017
  through December 2020. The source’s March 2018 resource contains
  demand data, so that observation is absent. Station counts include
  each transfer station on each line it serves; June–November 2018
  lengths include 5.5 km of Line 15 in assisted operation.

- Added
  [`read_metro_infrastructure()`](https://viniciusoike.github.io/metrosp/reference/read_metro_infrastructure.md)
  for the published dataset, using the existing release and cache
  client. Older vintages without the asset return an error.

- Added Line 5 after the ViaMobilidade handover to
  `line_transported_monthly` and `station_transported_monthly`, from
  August 2018. The Insper Dataverse count includes transfers, so it is
  the transported measure, and the source changes from METRO to the
  Dataverse on August 4, 2018. May 2019 stays absent because the feed
  misses Sunday, May 26. The bundled snapshot predates these rows; read
  them with
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
  ([\#75](https://github.com/viniciusoike/metrosp/issues/75),
  [\#76](https://github.com/viniciusoike/metrosp/issues/76)).

- Added August 2018 for Line 5 to `line_entries_monthly`. The month adds
  up METRO’s count for August 1-3 and the Dataverse count for August
  4-31 ([\#76](https://github.com/viniciusoike/metrosp/issues/76)).

- `read_metro_demand("station_transported_monthly")` no longer drops
  Line 5 rows from August 2018 onward when it reads a 1.x vintage. Those
  vintages also hold months the feed covers only in part, such as August
  2018 and May 2019
  ([\#75](https://github.com/viniciusoike/metrosp/issues/75)).

- Line 15 now has a `total` of zero from March to May 2020 in the
  published `line_entries_monthly` and `line_transported_monthly`,
  instead of `NA`. METRO reports that the line did not operate in those
  months. The averages and the daily peak stay `NA`, and the bundled
  snapshot keeps `NA` in all metrics until the next refreeze
  ([\#76](https://github.com/viniciusoike/metrosp/issues/76)).

- Corrected the definition of Line 5 entries. The documentation said
  they count turnstiles only, but they include transfers arriving from
  Lines 1 and 2 from September 28, 2018, when those interchanges opened.
  A journey between Line 5 and Line 1 or 2 therefore counts twice when
  entries are summed across lines, in either direction. The 2.0.0
  entries below are corrected too
  ([\#75](https://github.com/viniciusoike/metrosp/issues/75)).

## metrosp 2.1.0

CRAN release: 2026-11-30

- Changed the package title from “São Paulo Metro Passenger Demand Data”
  to “São Paulo Metro System Data” and rewrote the `DESCRIPTION`
  `Description` to cover both demand and service data. No data or
  behavior changed.

- Added `line_service_monthly`, the monthly minimum interval between
  trains and commercial speed for Lines 1, 2, 3, and 15 from January
  2021, sourced from METRO’s *oferta* tables
  ([\#3](https://github.com/viniciusoike/metrosp/issues/3)).

- Added
  [`read_metro_service()`](https://viniciusoike.github.io/metrosp/reference/read_metro_service.md),
  which reads the published version of `line_service_monthly` from the
  same releases and cache as
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md).

- Lines 4 and 5 monthly data now keep only months the Insper Dataverse
  feed covers day by day. The feed’s latest month is often incomplete,
  and Line 5 misses days in August 2018 and May 2019; those months are
  dropped from `line_entries_monthly` rather than published as partial
  totals, and `station_transported_monthly` now withholds Line 4’s
  latest month until the feed completes it. Line 5 in
  `line_transported_monthly` now ends in July 2018, because METRO’s
  August 2018 figures cover only the days before the handover. The
  bundled snapshot keeps these months until the next refreeze
  ([\#56](https://github.com/viniciusoike/metrosp/issues/56)).

## metrosp 2.0.0

CRAN release: 2026-10-06

### Breaking changes

The exported datasets now use a consistent
`<grain>_<measure>_<frequency>` convention:

| 1.x name                 | 2.0 name                      |
|--------------------------|-------------------------------|
| `passengers_entrance`    | `line_entries_monthly`        |
| `passengers_transported` | `line_transported_monthly`    |
| `station_averages`       | `station_transported_monthly` |
| `station_daily`          | `station_entries_daily`       |
| `lines`                  | `rail_lines`                  |
| `stations`               | `rail_stations`               |
| `station_inauguration`   | Unshipped                     |
| `calendar_spo`           | Unchanged                     |
| `metro_colors`           | Unchanged                     |

- Removed the published `line_number = 99` system rows from
  `line_entries_monthly` and `line_transported_monthly`. They did not
  provide a consistent whole-network measure. No clean network total
  exists across operators: entries on the METRO lines and on Line 5
  include transfers arriving from other operators, while Line 4 counts
  turnstiles only. Do not sum transported counts because interchange
  journeys are counted on every line used. Corrected the operator for
  Line 5 in `rail_lines` and `rail_stations` to ViaMobilidade
  ([\#22](https://github.com/viniciusoike/metrosp/issues/22)).

- Renamed the station monthly dataset to `station_transported_monthly`:
  METRO’s file measures transported passengers (boardings plus
  transfers), not turnstile entries. Summed over a line’s stations its
  `mdu` usually comes within 2% of the line’s `mdu` in
  `line_transported_monthly`.

- Dropped Line 5 rows from August 2018 onward from
  `station_transported_monthly`. After the ViaMobilidade handover the
  Dataverse feed gives one Line 5 count, which does not separate
  transfers from turnstile entries; station data for that era stays in
  `station_entries_daily`. METRO-era Line 5 (January 2016 to July 2018)
  is unchanged.

- Added Line 4 to `line_transported_monthly` from January 2012 with all
  five metrics, summing turnstile entries and transfers from the
  Dataverse feed. Line 5 stays absent after August 2018: its feed does
  not separate transfers, and the package publishes its counts only as
  entries.

- `line_transported_monthly` now counts individual passengers, like the
  other demand datasets. METRO publishes transported counts in
  thousands, and 1.x kept that unit; `value` is now multiplied by 1000.
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
  rescales 1.x release assets the same way.

- Replaced `metrosp_cache_dir()`, `metrosp_cache_enable()`, and
  `metrosp_cache_list()` with
  [`metrosp_cache()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache.md),
  which returns the cache listing and prints its location. Downloads now
  use the platform-specific
  [`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html) cache by
  default; `cache = FALSE`, `options(metrosp.cache_dir = "/path")`, and
  `METROSP_CACHE_DIR` continue to opt out or override the location.
  [`metrosp_cache_clear()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache_clear.md)
  removes only package-managed vintage directories, preserving unrelated
  files in a custom cache root. A cached vintage left unused for 90 days
  is deleted on the next read
  ([\#26](https://github.com/viniciusoike/metrosp/issues/26)).

- [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
  accepts the new dataset names and detects 1.x asset names from each
  release manifest, including the rolling `data-latest` release. A 1.x
  asset is translated to the 2.0 contract on read — columns renamed,
  `station_id` filled in, and the `line_number = 99` rows dropped — so a
  read returns the same shape and the same totals whichever vintage it
  came from. An unrecognized `vintage` is now an error rather than a
  silent fall back to the bundled snapshot
  ([\#25](https://github.com/viniciusoike/metrosp/issues/25)).

- Unshipped the incomplete `station_inauguration` dataset without
  replacement. Its source and builder remain under `data-raw/` for
  future curation
  ([\#25](https://github.com/viniciusoike/metrosp/issues/25)).

- Added a stable, opaque `station_id` to both station-demand datasets
  and the station geometry table. Named station members retain their
  official `station_name`, while officially documented physical
  interchange complexes share an ID across lines and modes. Complex
  membership comes from a committed, source-backed crosswalk rather than
  name or distance inference
  ([\#24](https://github.com/viniciusoike/metrosp/issues/24)).

- Standardized the four demand datasets on `value`, renamed the metric
  columns to `metric`, `metric_name`, and `metric_name_pt`, made
  `station_transported_monthly` explicitly use the `mdu` metric, and
  made `year` and `line_number` integer columns. `calendar_spo` now uses
  `is_optional_holiday` and `is_long_weekend`
  ([\#23](https://github.com/viniciusoike/metrosp/issues/23)).

#### Migrating from 1.x

The `metric` rename changes meaning: in 1.x it contained the English
label, while in 2.0 it contains the stable abbreviated code. Code that
groups, filters, or pivots on metric columns should use this mapping:

| 1.x column   | 2.0 column       | Meaning                              |
|--------------|------------------|--------------------------------------|
| `metric_abb` | `metric`         | Stable code such as `total` or `mdu` |
| `metric`     | `metric_name`    | English display label                |
| `metric_pt`  | `metric_name_pt` | Portuguese display label             |

The measure columns `passengers` and `avg_passenger` are now
consistently named `value`. The calendar columns `is_ponto_facultativo`
and `is_feriadao` are now `is_optional_holiday` and `is_long_weekend`.

`line_transported_monthly$value` is 1000 times its 1.x value. Remove any
`* 1000` your code applied before comparing it with the entry counts.

Code that previously used `line_number == 99` has no replacement network
total: entries on the METRO lines and on Line 5 include transfers from
other operators while Line 4 counts turnstiles only, and transported
counts double-count interchange journeys. Do not sum transported counts:
a passenger is counted on every line used, so interchange journeys would
be counted more than once.

Only vintages that were actually published can be pinned. The first
dated archive is `data-2026-09`; earlier year-month tags do not exist.

### Minor improvements and fixes

- Fixed
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
  keeping a dated vintage’s cached manifest forever. Dated manifests now
  expire on `metrosp.cache_ttl` like `data-latest`, so a month
  republished after the first read is picked up. Monthly vintages are
  revisable within their month, not immutable.

- Fixed archived station-name lookup failing when `sf` is attached.

- Fixed the package description and the data article describing station
  demand as entries. `station_transported_monthly` reports average
  weekday passengers transported, and `station_entries_daily` counts
  transfers from other operators but not transfers between METRO lines.

- Fixed
  [`metrosp_cache_clear()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache_clear.md)
  and
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
  accepting `vintage` values such as `"data-latest/.."` that resolve
  outside the cache’s vintage directories. `vintage` now accepts only
  `"latest"` or a year-month, with or without the `data-` prefix.

- Corrected the `station_entries_daily` docs: monthly station sums
  usually match line totals in `line_entries_monthly` but can differ by
  a fraction of a percent
  ([\#43](https://github.com/viniciusoike/metrosp/issues/43)).

- Excluded `.posit/` from source package builds
  ([\#42](https://github.com/viniciusoike/metrosp/issues/42)).

## metrosp 1.3.0

### New features

- Added
  [`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md),
  which reads the four demand datasets from the published GitHub
  releases instead of the bundled snapshot. `vintage` pins a dated
  monthly batch, and `source` chooses between the cache, a download, and
  the bundled data.
- Added `metrosp_cache_dir()`, `metrosp_cache_enable()`,
  `metrosp_cache_list()`, and
  [`metrosp_cache_clear()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache_clear.md).
  Downloads land in a session-temporary directory until you allow a
  persistent cache.

### Documentation

- Split the data dictionary in two. The vignette now defines the columns
  and types of every dataset; the new “Metro Demand Data” article
  carries the coverage windows by line, the known source defects, and
  the counting conventions.
- Added the published-data workflow to the getting started vignette and
  the README. The examples still run on the bundled datasets.

The bundled snapshot is unchanged in this release.

## metrosp 1.2.1

CRAN release: 2026-09-03

### Datasets

- Refroze the bundled snapshot with the latest upstream refresh, adding
  July 2026 observations where published. The monthly line and station
  datasets now cover the new month, and `station_daily` includes
  observations through July 31, 2026.

## metrosp 1.2.0

### Datasets

- Extended METRO coverage back to January 2016 for
  `passengers_entrance`, `passengers_transported`, and
  `station_averages`.
- Added January–September 2017 to `passengers_entrance`,
  `passengers_transported`, and `station_averages`. METRO published
  those months only as PDFs without a text layer; they were transcribed
  from the rendered pages and reconciled against the totals printed
  beside them.
- July 2017 remains absent from `passengers_entrance` for Lines 1, 2, 3,
  5, and 15, and for the network total. The file METRO published under
  that name repeats the transported table, so no entrance figures exist
  for that month. Line 4 comes from the Dataverse and is unaffected.
- June 2017 has no network total (`line_number = 99`) in
  `passengers_transported`. The report reprinted May’s network column;
  the per-line values for June are unaffected.
- Refroze the shipped snapshot through June 2026 (Lines 4 and 5 end
  earlier, in March and April 2026, since the Dataverse source lags
  METRO).

### Bug fixes

- Corrected `mdu`, `msa`, `mdo`, and `max` for Lines 4 and 5 in
  `passengers_entrance`, across the whole series. The Dataverse source
  is station-level, and the averages and daily peak were taken over
  station-days rather than over line-day totals, so each was divided by
  the number of stations reporting that month. Values rise by roughly 5
  to 17 times depending on the line and the year. `total` is unchanged.
  Anyone comparing Line 4 or 5 averages against an earlier release
  should expect a break.
- Fixed metric labels resolving to `NA` for 2016–2019 in
  `passengers_entrance` and `passengers_transported`. The lookup keyed a
  named vector on accented Portuguese text, which stops matching outside
  a UTF-8 locale, so a build could drop every label without erroring.
  Station names and line numbers in `station_averages` were affected the
  same way. The pipeline now refuses to run outside a UTF-8 locale.

### Pipeline

No exported value changes. The snapshot was refrozen for two structural
differences: `metric_abb` in `passengers_entrance` and
`passengers_transported` no longer carries a stray `names` attribute,
and `station_averages` drops one all-`NA` row (Jardim Colonial, January
2022).

- Replaced the per-year, per-line row-offset tables in the
  station-average and passenger readers with block detection over the
  file’s own text. The readers locate each line’s table by its `LINHA …`
  / `DEMANDA …` header and take the line roster from that header, so a
  source that adds a title row or drops a line no longer needs a
  hand-edited offset. One reader now serves 2016 and 2020 onward, and
  another serves the 2017–2019 monthly files.
- Removed `.import_stn_avg_2016()`, `get_skip_offset()`,
  `read_csv_stations_average()`, and `clean_stations_average()`, all
  superseded by the shared readers.
- Fixed the 2016 line-level reader placing Line 5 in Line 15’s column.
  The committed CSVs were already correct, so no exported value changes;
  the fix is what keeps a future re-import of the 2016 files correct.
- Collapsed three copies of the line-name lookup into
  `dim_line$line_name_full`, and derived `metro_lines` from `dim_line`
  instead of restating it.
- Renamed the pipeline’s functions onto one vocabulary (`psg_line`,
  `stn_avg`, `stn_daily`, suffixed by era) and dropped the `.` prefix.
- Required dplyr 1.2.0, for
  [`filter_out()`](https://dplyr.tidyverse.org/reference/filter.html)
  and
  [`replace_values()`](https://dplyr.tidyverse.org/reference/recode-and-replace-values.html).
- `data-publish.yaml` now writes each batch to a dated `data-YYYY-MM`
  release tag as well as the rolling `data-latest` tag, so a batch stays
  retrievable after `data-latest` moves on.

### Documentation

- Documented that `passengers_transported` reports thousands of
  passengers, while the other demand datasets count individual
  passengers.
- Documented a defect in the Line 1 station averages for
  February–June 2016. The values run short and are misallocated across
  stations, so those five months should be excluded from station-level
  baselines.
- Corrected the end of Line 5 coverage in `passengers_transported` to
  August 2018, the month of the ViaMobilidade handover.
- Added the frozen-snapshot vintage and the `data-latest` release to the
  package landing page and both vignettes.
- Regenerated the time-coverage figures and their alt text against the
  new snapshot.

## metrosp 1.1.1

### Datasets

- `passengers_entrance`, `passengers_transported`, and `station_daily`
  rebuilt through April 2026.

### Vignettes

- Added time-coverage-by-line charts and tables to the data dictionary
  for all four core datasets (previously only `passengers_entrance` had
  one).
- Rewrote the “Core datasets” sections of the data dictionary to follow
  a single consistent structure (columns table, glimpse, time coverage).
- Reordered the interchange-stations table by reference line and station
  name, and fixed assorted typos and wording issues.

## metrosp 1.1.0

### Datasets

- Added `calendar_spo`: a São Paulo holiday and business-day calendar
  (2012–2030) covering national, state, and municipal holidays, for use
  in demand seasonality and business-day adjustments.
- Removed the `forecasts` and `forecast_accuracy` exports. These were
  exported in 1.0.0 by mistake: `metrosp` is an observed-demand data
  package and forecasting belongs downstream, so they should never have
  shipped.
- Removed the `metro_lines` export. Its line-name columns (`line_name`,
  `line_name_pt`) are already denormalized onto every passenger/station
  dataset, and the full line list (including planned and CPTM lines) is
  available in `lines`. It remains an internal join dimension in the ETL
  pipeline.
- `station_daily$line_number` / `station_daily$year` are now `integer`
  (previously `double`), matching the other datasets. Values are
  unchanged.

### Data quality

- Station names are now canonicalized consistently across the demand
  datasets (`station_averages`, `station_daily`) and the geometry
  datasets (`stations`), so a station joins cleanly across sources.
- Fixed footnote-digit and sponsor-name contamination in station names
  (e.g. stray trailing digits and parenthesized line numbers).
- Trailing unpublished `NA` rows are now trimmed per line during
  assembly; interior `NA`s (e.g. station outages) are preserved. All
  datasets rebuilt.
- Refreshed the 2017–2019 source CSV.
- Fixed a duplicate row in `stations` (Vila Mariana, Line 1) caused by
  the GeoSampa import not deduplicating after the name/join cleanup
  step. Added a regression test asserting `stations` has no duplicate
  rows.
- Fixed a row-skip bug in the passenger-by-line CSV parser
  (`passengers_entrance`, `passengers_transported`): a hardcoded
  per-year header offset was one row short of where the source’s “Jan”
  row actually landed, which shifted every month’s figures up one slot
  (February’s numbers were recorded as January’s, and so on) and mistook
  the annual total row for December. The offset is now detected
  dynamically per file instead of hardcoded, since the header length has
  drifted release to release.
- Fixed a `targets` caching gap where the METRO CSV download target
  returned a constant directory path, so a fresh download never
  invalidated the downstream parsers (`entrance_current`,
  `transported_current`, `averages_current`, `daily_current`) – they
  kept serving stale cached data even right after a real re-download.
  The target is now content-hashed against the downloaded files
  themselves.

### Data pipeline

- The `data-raw/` ETL now runs as a
  [targets](https://docs.ropensci.org/targets/) pipeline
  ([`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html)),
  replacing the flag-driven `run_pipeline.R` orchestrator. Pipeline
  functions live in `data-raw/R/`; the legacy scripts remain and produce
  identical output. See `CLAUDE.md` for the workflow.
- Gated refreshes (download, historical re-import, Dataverse) are
  controlled by environment-variable flags via
  [`tarchetypes::tar_force()`](https://docs.ropensci.org/tarchetypes/reference/tar_force.html)
  and skip cleanly when the flags are off.

## metrosp 1.0.0

CRAN release: 2026-05-05

- Initial CRAN submission.
