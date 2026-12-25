# Roadmap: Additional METRO SP Datasets

Internal planning document for candidate datasets from the METRO SP transparency
portal not yet in the package.

## Summary

The portal hosts 156 datasets. Most are contracts, governance PDFs, and
COVID-era procurement docs with no transit-analytics value. Six candidates
beyond the current `demanda`/`oferta` feed are worth considering.

## Tier 1 — Built

### Infraestrutura - Dados de linhas e estações

- **URL:** `/dataset/infraestrutura-dados-de-linhas-e-estações`
- **Description:** Monthly CSVs (2019-2026) with line extension (km), station
  counts, and inauguration dates. Also includes station code (sigla) reference.
- **Format:** CSV (machine-readable), one file per month.
- **Why it fits:** Structured, monthly frequency, complements existing demand and
  service data. Adds supply-side infrastructure metrics (network length, station
  count over time).
- **Status:** BUILT for 2.2.0 as `line_infrastructure_monthly` (#4), with
  station counts and line length for Lines 1, 2, 3, and 15.
- **Coverage:** 38 dated months, October 2017 to December 2020, without March
  2018. The 2021-2025 CSVs and the 2026 PDF are annual and state no observation
  month, so they are left out. See `data-raw/inputs/infrastructure_audit.md`.
- **Not extracted:** transfer and integration stations, bus terminals, fleet
  cars, headway, maximum speed, and commercial speed. The same files hold them.
- **Inauguration dates (#2):** published only as a PDF on the same page. They
  still need checking before they ship as a column of `rail_stations`.

## Tier 2 — Conditional (inspect PDFs first)

These datasets have potential but require a feasibility assessment before
committing. The primary risk is that most are PDF-only or have inconsistent
formats that would require heavy parsing.

### Pesquisa de Caracterização Socioeconômica dos Passageiros

- **URL:** `/dataset/pesquisa-de-caracterização-socioeconômica-dos-passageiros-e-seus-hábitos-de-viagem`
- **Description:** Biennial survey of passenger socioeconomic profile and travel
  habits. 8 PDFs.
- **Value:** Demographic complement to demand data. Could enable
  income-mode-choice analysis.
- **Challenge:** PDF-only. Would need table extraction or OCR. Survey microdata
  (if available) would be ideal but likely only published as summary tables.
- **Gate:** Inspect 1-2 PDFs. If they are clean data tables, proceed. If they
  are graphical reports, drop.

### Pesquisa de Mobilidade Urbana

- **URL:** `/dataset/pesquisa-de-mobilidade-urbana`
- **Description:** Smaller-sample interim survey to check for shifts in the full
  OD survey. 2 zips.
- **Value:** More frequent mobility snapshot than the biennial OD survey.
- **Challenge:** Zip contents unknown. May be PDF reports or microdata. If
  microdata, same weight/stratification complexity as the full OD survey.
- **Gate:** Unzip and inspect contents. If summary tables in clean format,
  proceed. If microdata with weights, assess whether to include or defer.

### Ouvidoria

- **URL:** `/dataset/ouvidoria`
- **Description:** Ombudsman/complaint records. 16 data files + 85 PDFs + 59
  docx.
- **Value:** Service quality signal. Complaint volume by category over time.
- **Challenge:** Mixed formats. Data files may be structured but inconsistent
  across 85 PDFs. Free-text fields likely. Requires NLP for categorization.
- **Gate:** Inspect the 16 data files. If they are structured and span a useful
  time range, this becomes viable. If they are monthly PDFs requiring OCR,
  deprioritize.

### Relatório de Expansão, Obras e Modernização

- **URL:** `/dataset/relatório-de-expansão-obras-e-modernização`
- **Description:** 92 PDFs on expansion works and modernization.
- **Value:** Qualitative + quantitative tracking of infrastructure projects.
- **Challenge:** 92 PDFs, no structured data format. Would need extraction of
  project status tables. High effort, uncertain yield.
- **Gate:** Inspect 2-3 PDFs. If they contain consistent tabular data on project
  milestones, consider a curated extraction. If they are narrative reports,
  drop.

### SIC - Serviço de Informações ao Cidadão

- **URL:** `/dataset/sic-serviço-de-informações-ao-cidadão`
- **Description:** Information access requests. 1 data file + 37 PDFs + 33 docx.
- **Value:** Low. Metrics on information requests are marginal for transit
  analysis.
- **Challenge:** Same mixed-format issues as Ouvidoria.
- **Gate:** Low priority. Only revisit if Ouvidoria proves tractable and there
  is demand.

### Canais de Atendimento - Gerência de Operações

- **URL:** `/dataset/canais-de-atendimento-gerência-de-operações`
- **Description:** Customer service channel statistics. 69 PDFs + 4 zips.
- **Value:** Moderate. Info on service desk usage, lost-and-found, accessibility
  services.
- **Challenge:** 69 PDFs. Unknown structure.
- **Gate:** Inspect 1-2 PDFs. Only if they contain clean monthly time series.

## Dropped

### Pesquisa Origem e Destino

- **URL:** `/dataset/pesquisa-origem-e-destino`
- **Reason:** Full OD survey is a standalone package. Microdata with sampling
  weights, stratification, and trip-level detail. Would need its own
  infrastructure (survey weights, expansion factors, geographic crosswalks).
  Out of scope for metrosp.

## Principles for inclusion

1. **Structured data preferred.** CSV/XLSX over PDF. PDF-only datasets require a
   strong justification.
2. **Time series over cross-section.** The package's value is in longitudinal
   data. One-off surveys are less useful.
3. **Complements existing datasets.** Demand + service + spatial + infrastructure
   is the core. New datasets should extend, not duplicate.
4. **Parsable without OCR.** If a dataset requires OCR as the primary extraction
   path, it is unlikely to be maintainable.
5. **Clear provenance.** The dataset must have a stable source URL and update
   cadence.
