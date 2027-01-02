#!/usr/bin/env bash
set -euo pipefail

processed_status=$(git status --porcelain --untracked-files=all -- data-raw/outputs/processed/)
if [[ -n "$processed_status" ]]; then
  echo "::error::Processed inputs already contain edits. Use a clean checkout for the refresh."
  exit 1
fi

export METROSP_DATAVERSE=false METROSP_DOWNLOAD=false
export METROSP_HISTORICAL=false METROSP_FREEZE=false METROSP_INFRASTRUCTURE=false

dataverse_failed=false
if METROSP_DATAVERSE=true Rscript -e 'targets::tar_make(names = "dataverse_refresh")'; then
  echo "Dataverse source refresh succeeded."
else
  dataverse_failed=true
  echo "METROSP_DATAVERSE_FAILED=true" >> "$GITHUB_ENV"
  echo "::warning::Dataverse source refresh failed. Keeping the checked-in Lines 4/5 data."
fi

metro_failed=false
metro_blocked=""
metro_report=data-raw/outputs/metro-blocked.txt
rm -f "$metro_report"
if METROSP_DOWNLOAD=true Rscript -e 'targets::tar_make(names = "metro_current_refresh")'; then
  # One line per table that kept its checked-in data, joined into one value.
  if [[ -s "$metro_report" ]]; then
    metro_blocked=$(tr -d '\r' < "$metro_report" | paste -s -d ';' - | sed 's/;/; /g')
    echo "METROSP_METRO_BLOCKED=$metro_blocked" >> "$GITHUB_ENV"
    echo "::warning::Some METRO tables keep the checked-in data. $metro_blocked"
  else
    echo "METRO source refresh succeeded."
  fi
else
  metro_failed=true
  echo "METROSP_METRO_FAILED=true" >> "$GITHUB_ENV"
  echo "::error::METRO source refresh failed. Stopping before change detection and publication."
fi

# The workflow starts from a clean checkout. Discard any partial source writes.
if [[ "$dataverse_failed" == true ]]; then
  git restore --source=HEAD --worktree -- 'data-raw/outputs/processed/*_lines_4_5.csv'
fi
if [[ "$metro_failed" == true ]]; then
  git restore --source=HEAD --worktree -- 'data-raw/outputs/processed/*_current.csv'
  exit 1
fi

infrastructure_failed=false
if METROSP_INFRASTRUCTURE=true Rscript -e 'targets::tar_make(names = "infrastructure_refresh")'; then
  echo "Infrastructure source refresh succeeded."
else
  infrastructure_failed=true
  echo "METROSP_INFRASTRUCTURE_FAILED=true" >> "$GITHUB_ENV"
  echo "::warning::Infrastructure source refresh failed. Keeping the checked-in infrastructure data."
  git restore --source=HEAD --worktree -- data-raw/outputs/processed/metro_sp_infrastructure.csv
fi

if ! Rscript -e 'targets::tar_make()'; then
  echo "::error::Offline build failed. Stopping before change detection and publication."
  exit 1
fi

partial="The METRO source refresh succeeded."
if [[ -n "$metro_blocked" ]]; then
  partial="These METRO tables could not be refreshed, so their METRO lines come from the last checked-in batch: $metro_blocked. The other METRO tables were refreshed."
fi
if [[ "$dataverse_failed" == true ]]; then
  partial+=" The Insper Dataverse refresh failed, so the Lines 4/5 source files come from the last checked-in batch."
fi
if [[ "$infrastructure_failed" == true ]]; then
  partial+=" The METRO infrastructure refresh failed, so that source file comes from the last checked-in batch."
fi
if [[ -n "$metro_blocked" || "$dataverse_failed" == true || "$infrastructure_failed" == true ]]; then
  echo "METROSP_PARTIAL_REFRESH=$partial" >> "$GITHUB_ENV"
fi
