# Plan: calendar_spo holiday rules (issue #41, release 2.1.1)

Status: steps 1–8 done on `fix/41-calendar-holidays`. Not pushed.

## Decisions

1. Optional weekdays (ponto facultativo) count as business days.
   `is_business_day = !is_weekend & !is_holiday` stays.
2. The reference for optional-day status is São Paulo city municipal
   administration.
3. Optional days are projected through 2030 where no decree exists. Projected
   rows follow the Carnival, Ash Wednesday, Servidor Público, and Christmas Eve
   rules below.
4. Good Friday follows its statutory origin: `municipal`, from Lei 9.093/1995
   art. 2 and Lei 14.485/2007.
5. Compensated closures (suspensions with hours owed back) keep
   `is_optional_holiday = FALSE` unless a decree names the date as optional.
6. Servidor Público optional day is included only in years with a decree.

## Rules

Source of truth: the holiday audit thread,
`t3-thread://v2/7105d961-6dc3-4331-b341-8d457b633dc1/thread:delegated-task:command%3Amcp%3Acd05db2e-5a48-4feb-8bd1-1080414c7905%3Adelegate-task%3Aa5950e84-e646-4fea-8c94-89609e6c231d`.
Each row there lists its instrument and confidence.

| Item | Rule | Years |
|---|---|---|
| Carnival Monday/Tuesday | Optional, not holiday. Easter − 48 / − 47. | All, except 2021 (cancelled, Decreto 60.060/2021). |
| Ash Wednesday | Optional until noon. Easter − 46. | All, except 2021. |
| Corpus Christi | Municipal holiday. Easter + 60. Moved in 2020 (May 20), 2021 (March 26, 31), and 2022 (June 16 optional only). | All. |
| Consciência Negra | Municipal to 2022, state 2023, national 2024+. Moved in 2020 (May 21), 2021 (March 29), and 2022 (April 1). | All. |
| Good Friday | Municipal. Easter − 2. | All. |
| Aniversário de São Paulo (Jan 25) | Municipal. The 2022 date was anticipated into 2021. | All. |
| Data Magna (Jul 9) | State. Moved to May 25 in 2020 (Lei 17.264/2020). | All. |
| Servidor Público (Oct 28) | Optional day on the observed date. Observed dates: 2013 Oct 28, 2014 Oct 31, 2015 Oct 30, 2016 Oct 24, 2018 Oct 28, 2019 Oct 28, 2020 Oct 30, 2021 Nov 1, 2022 Oct 28, 2023 Oct 28, 2024 Oct 28, 2025 Oct 27, 2026 Oct 30. Projected 2027–2030 on Oct 28. | 2013–2030. None verified for 2012 or 2017. |
| Dec 24 / Dec 31 | Optional. | Decree years, 2024–2025 at least. Projected 2027–2030. |
| Original dates moved by decree (e.g. June 11, 2020; Nov 20, 2020–2022; June 16, 2022) | Holiday removed. Optional only where a decree says so. | As listed in the thread. |

## Open items

1. **`is_projected` column.** The audit recommends adding it so users can tell
   projected optional days from decreed ones. This changes `schema.json`, so
   it belongs in this refreeze. Recommended: add it.
2. **Holiday names on optional-only rows.** Keep the optional name
   (e.g. "Carnaval (segunda-feira)") and set `holiday_scope = NA`. This matches
   the test "holiday_scope is set only for legal holidays".
3. **Evidence gaps.** 2012–2017 exceptional closures, 2014 and 2022 World Cup
   working hours, the 2015 Portaria chronology, and the 2021-06-03 optional
   status are not fully verified. Document them as gaps; do not infer them.

## Implementation order

1. [x] Tests (done): `tests/testthat/test-calendar-holidays.R`, red.
2. [x] Builder: rewrite `holidays_for_year()` as a table of dated rules, with year
   overrides for 2020–2022. Compute Carnival, Ash Wednesday, and Corpus Christi
   from Easter.
3. [x] Recompute `is_holiday`, `holiday_scope`, `is_optional_holiday`,
   `is_business_day`, and `is_long_weekend` from the legal-holiday rows only.
4. [x] Make the test "the default calendar build matches the frozen snapshot" pass
   after the refreeze.
5. [x] Writer: `write_all_data()` accepts a dataset selection. `METROSP_FREEZE`
   without a selection still writes all nine. The selector writes only
   `calendar_spo.rda`. Test that the other eight files keep their hashes, and
   that an invalid selection fails before any write.
6. [x] Refreeze: `METROSP_FREEZE_DATASETS=calendar_spo` through the pipeline.
   Regenerate `schema.json` for `calendar_spo` only, if `is_projected` is added.
7. [x] Docs: roxygen for `calendar_spo` (is_holiday, holiday_scope,
   is_optional_holiday, is_projected), the data dictionary, NEWS 2.1.1, and the
   "current through" line.
8. [x] Package checks: `devtools::test()`, `R CMD check --as-cran` on the tarball.

## Not in this plan

- Tests for `write_all_data()` selection and hash checks are step 5. They are
  not written yet.
- Pushing or opening a PR waits for your go-ahead.

## Deviations recorded during implementation

1. The test for the anticipated 2022 Consciência Negra holiday expected
   2022-04-01. The audit and Decreto 60.131/2021 place it on 2021-04-01, so the
   test now expects 2021-04-01 as a municipal holiday and 2022-04-01 as an
   ordinary day.
2. The builder follows the full audit table, beyond the summary rules above:
   June 12, 2014 (World Cup opening, Lei 15.996/2014) is a municipal holiday;
   June 1, 2018 and May 22, 2020 are decreed optional days; the five 2021
   anticipated holidays (March 26, 29, 30, 31 and April 1) are all included;
   December 24 and 31 are optional in every decree year except 2017 and 2023,
   when they fell on Sundays and no decree lists them.
3. `is_projected` is the last column, so existing positional code keeps
   working. It is `TRUE` only for optional days after 2026, the last decree
   year; statutory holidays after 2026 are `FALSE`.
4. `schema.json` gained `is_projected` before the refreeze, because the
   `schema_ok` gate runs ahead of `write_rda`. The entry was edited as text so
   the other entries stay byte-identical.
5. The "current through" line in `R/data.R` was left alone: it describes the
   demand data vintage, which this refreeze does not touch.
6. `usethis` was added to Suggests for `test-write-data.R`.

